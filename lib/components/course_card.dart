import 'package:fitrope_app/style.dart';
import 'package:fitrope_app/utils/course_action_style.dart';
import 'package:fitrope_app/types/fitrope_user.dart';
import 'package:fitrope_app/utils/capacity_color.dart';
import 'package:fitrope_app/utils/course_images.dart';
import 'package:fitrope_app/utils/course_type_style.dart';
import 'package:fitrope_app/types/course_type.dart';
import 'package:fitrope_app/pages/protected/user_detail_page.dart';
import 'package:fitrope_app/api/authentication/get_users.dart';
import 'package:fitrope_app/api/courses/subscribe_to_course.dart';
import 'package:fitrope_app/api/courses/delete_course.dart';
import 'package:fitrope_app/api/courses/recount_course_subscribed.dart';
import 'package:fitrope_app/api/courses/leave_waitlist.dart';
import 'package:fitrope_app/utils/snackbar_utils.dart';
import 'package:fitrope_app/components/attendance_toggle.dart';
import 'package:fitrope_app/components/self_checkin_button.dart';
import 'package:fitrope_app/types/attendance_record.dart';
import 'package:fitrope_app/utils/attendance_window.dart';
import 'package:flutter/material.dart';
import 'package:fitrope_app/types/course.dart';

enum CourseState {
  NULL,
  EXPIRED,
  CAN_SUBSCRIBE,
  FULL,
  SUBSCRIBED,
  LIMIT,
  SUBSCRIBE_LIMIT,
  CLOSED,
  CAN_WAITLIST,
  IN_WAITLIST,
  WAITLIST_SPOT_AVAILABLE,
}

class CourseCard extends StatefulWidget {
  final String courseId;
  final Course course;
  final String title;
  final TextStyle? titleStyle;
  final String description;
  final TextStyle? descriptionStyle;
  final VoidCallback? onClick;
  final Future<void> Function()? onClickAction;
  final CourseState courseState;
  final int? capacity;
  final int? subscribed;
  final List<String>? subscribersNames;
  final Future<List<String>> Function()? loadSubscriberNames;
  final int rosterVersion;
  final List<FitropeUser>? subscribersUsers;
  final List<FitropeUser>? waitlistUsers;
  final VoidCallback? onDuplicate;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;
  final VoidCallback onRefresh; // Callback per aggiornare la lista
  final bool isAdmin;
  final String? userRole; // Ruolo dell'utente corrente
  final bool
      showClickableSubscribers; // Se true, mostra la lista cliccabile invece del dialog

  /// Ricalcolo server-side del contatore iscritti ("Correggi conteggio").
  /// Iniettabile per i test: la callable vera passa da Firebase.
  final Future<void> Function(String courseId) recountSubscribed;

  // ----- Presenze (la card resta presentazionale: la rete sta nel chiamante) -----
  /// Check-in del socio; null = niente da mostrare (non iscritto, staff...).
  final SelfCheckInState? selfCheckInState;
  final Future<bool> Function()? onSelfCheckIn;

  /// Staff titolare dentro la finestra: spunta "Presente" per riga.
  final bool canMarkAttendance;

  /// Staff dentro la finestra: pill "Presenti N" (anche se non titolare).
  final bool showPresentCount;

  /// Presenze per uid; null = non ancora caricate.
  final Map<String, AttendanceRecord>? attendanceRecords;
  final Set<String> pendingAttendanceUids;
  final void Function(FitropeUser user, bool present)? onToggleAttendance;

  /// Chiamata quando la lista iscritti viene APERTA (carica le presenze).
  final VoidCallback? onSubscribersExpanded;

  /// Avviso al posto dell'appello quando lo staff non può più segnare (es.
  /// Trainer a corso terminato: solo un Admin corregge i corsi passati).
  final String? attendanceNotice;

  const CourseCard({
    required this.courseId,
    required this.course,
    super.key,
    required this.title,
    this.courseState = CourseState.NULL,
    this.titleStyle,
    this.description = "",
    this.descriptionStyle,
    this.onClick,
    this.onClickAction,
    this.capacity,
    this.subscribed,
    this.subscribersNames,
    this.loadSubscriberNames,
    this.rosterVersion = 0,
    this.subscribersUsers,
    this.waitlistUsers,
    this.onDuplicate,
    this.onDelete,
    this.onEdit,
    required this.onRefresh,
    this.isAdmin = false,
    this.userRole,
    this.showClickableSubscribers = false,
    this.recountSubscribed = recountCourseSubscribed,
    this.selfCheckInState,
    this.onSelfCheckIn,
    this.canMarkAttendance = false,
    this.showPresentCount = false,
    this.attendanceRecords,
    this.pendingAttendanceUids = const {},
    this.onToggleAttendance,
    this.onSubscribersExpanded,
    this.attendanceNotice,
  });

  @override
  State<CourseCard> createState() => _CourseCardState();
}

class _CourseCardState extends State<CourseCard> {
  bool _isProcessing = false;
  bool _subscribersExpanded = false; // lista iscritti collassata di default

  // Colore della lista d'attesa: blu accento (come i marker del calendario)
  // invece dell'arancione, per restare leggibile anche sopra le immagini di
  // sfondo dal tono caldo, dove l'arancione si confondeva.
  static const Color _waitlistColor = Color.fromARGB(255, 37, 99, 235);

  DialogRoute<void>? _subscribersDialog;
  VoidCallback? _reloadSubscribers;

  @override
  void didUpdateWidget(CourseCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_subscribersDialog != null &&
        oldWidget.rosterVersion != widget.rosterVersion) {
      // The dialog lives in a separate route, outside the card's build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reloadSubscribers?.call();
      });
    }
  }

  @override
  void dispose() {
    final dialog = _subscribersDialog;
    if (dialog != null) {
      // A course or identity change replaces the keyed card. Remove only
      // its own dialog, after the Navigator has finished updating.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (dialog.isActive) dialog.navigator?.removeRoute(dialog);
      });
    }
    super.dispose();
  }

  Future<void> showSubscribersDialog() async {
    if (_subscribersDialog != null) return;
    Future<List<String>>? request;
    final initialNames = widget.subscribersNames ?? const <String>[];
    final dialog = DialogRoute<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: backgroundColor,
        title: const Text('Iscritti al corso'),
        content: StatefulBuilder(
          builder: (dialogContext, update) {
            void reload() {
              if (!mounted || !dialogContext.mounted) return;
              update(() => request = null);
            }

            _reloadSubscribers = reload;
            return FutureBuilder<List<String>>(
              future: request ??=
                  mounted ? widget.loadSubscriberNames?.call() : null,
              initialData: initialNames,
              builder: (_, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                      heightFactor: 1, child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Impossibile caricare gli iscritti.'),
                    TextButton(onPressed: reload, child: const Text('Riprova')),
                  ]);
                }
                final names = snapshot.data ?? const <String>[];
                if (names.isEmpty) return const Text('Nessun iscritto');
                return SizedBox(
                  width: 300,
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: names.length,
                    itemBuilder: (_, i) => ListTile(title: Text(names[i])),
                  ),
                );
              },
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Chiudi',
              style: TextStyle(color: onPrimaryColor),
            ),
          ),
        ],
      ),
    );
    _subscribersDialog = dialog;
    try {
      await Navigator.of(context, rootNavigator: true).push(dialog);
    } finally {
      _subscribersDialog = null;
      _reloadSubscribers = null;
    }
  }

  void showDeleteConfirmationDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: backgroundColor,
        title: const Text('Elimina Corso'),
        content: Text(
          'Sei sicuro di voler eliminare il corso "${widget.title}"?\n\nQuesta azione eliminerà anche tutte le iscrizioni al corso.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Annulla',
              style: TextStyle(color: onPrimaryColor),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              if (widget.onDelete != null) {
                widget.onDelete!();
              }
            },
            child: const Text('Elimina', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _showUserDetails(BuildContext context, FitropeUser user) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => UserDetailPage(user: user)),
    );
  }

  void _showAddSubscriberDialog(BuildContext context) async {
    final result = await showDialog(
      context: context,
      builder: (context) => AddSubscriberDialog(
        courseId: widget.courseId,
        courseName: widget.title,
        existingSubscribers: widget.subscribersUsers ?? [],
        capacity: widget.capacity ?? 0,
      ),
    );

    // Se è stato aggiunto un utente, aggiorna la lista
    if (result == true) {
      widget.onRefresh();
    }
  }

  void _showRemoveUserConfirmationDialog(
    BuildContext context,
    FitropeUser user,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: backgroundColor,
        title: const Text('Rimuovi Iscrizione'),
        content: Text(
          'Sei sicuro di voler rimuovere ${user.name} ${user.lastName} dal corso "${widget.title}"?\n\n'
          'L\'utente riceverà il rimborso del credito se ha un pacchetto entrate.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              'Annulla',
              style: TextStyle(color: onPrimaryColor),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rimuovi', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await removeUserFromCourse(widget.courseId, user.uid);
        if (!mounted || !context.mounted) return;
        SnackBarUtils.showSuccessSnackBar(
          context,
          'Utente rimosso con successo dal corso',
        );
        // Aggiorna la lista
        widget.onRefresh();
      } catch (e) {
        if (!mounted || !context.mounted) return;
        SnackBarUtils.showErrorSnackBar(
          context,
          'Errore durante la rimozione: ${e.toString()}',
        );
      }
    }
  }

  // Funzione per verificare se il numero di iscritti effettivi differisce dal valore nel corso
  bool _hasEnrollmentMismatch() {
    if (widget.subscribersUsers == null || widget.subscribed == null) {
      return false;
    }
    return widget.subscribersUsers!.length != widget.subscribed!;
  }

  // Mostra il dialog per correggere il conteggio degli iscritti
  void _showCorrectCountDialog(BuildContext context) {
    if (widget.subscribersUsers == null || widget.subscribed == null) return;

    int actualCount = widget.subscribersUsers!.length;
    int storedCount = widget.subscribed!;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: backgroundColor,
          title: const Text('Correggi Conteggio Iscritti'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'È stata rilevata una discrepanza nel conteggio degli iscritti:',
                style: TextStyle(color: onPrimaryColor),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Conteggio attuale nel database: $storedCount',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Numero effettivo di iscritti: $actualCount',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Vuoi aggiornare il conteggio nel database con il numero effettivo di iscritti?',
                style: TextStyle(color: onPrimaryColor),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(
                'Annulla',
                style: TextStyle(color: onPrimaryColor),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                // Il context della CARD, non quello del dialog: dopo il pop
                // il dialog viene smontato prima che la callable risponda, e
                // con il suo context refresh e conferma non partirebbero.
                _correctSubscribedCount(context);
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
              child: const Text(
                'Correggi',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  // Corregge il conteggio degli iscritti nel database
  Future<void> _correctSubscribedCount(BuildContext context) async {
    try {
      await widget.recountSubscribed(widget.courseId);
      if (!mounted || !context.mounted) return;
      widget.onRefresh();

      // Mostra messaggio di successo
      SnackBarUtils.showSuccessSnackBar(
        context,
        'Conteggio iscritti aggiornato con successo!',
      );
    } catch (e) {
      if (!mounted || !context.mounted) return;
      SnackBarUtils.showErrorSnackBar(
        context,
        'Errore durante l\'aggiornamento: ${e.toString()}',
      );
    }
  }

  Widget _buildClickableSubscribersList(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header tappabile: espande/collassa la lista degli iscritti.
        Semantics(
          button: true,
          expanded: _subscribersExpanded,
          label:
              'Iscritti ${widget.subscribersUsers!.length} di ${widget.capacity}',
          hint: _subscribersExpanded
              ? 'Tocca per nascondere la lista iscritti'
              : 'Tocca per mostrare la lista iscritti',
          child: InkWell(
            onTap: () {
              setState(() => _subscribersExpanded = !_subscribersExpanded);
              if (_subscribersExpanded) widget.onSubscribersExpanded?.call();
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Su mobile titolo e pill non stanno sempre in una riga: il
                // titolo si accorcia e le pill vanno a capo (Wrap a destra),
                // invece di far traboccare la riga e tagliare il "+".
                Flexible(
                  flex: 2,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Iscritti (${widget.subscribersUsers!.length}/${widget.capacity}):',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: onPrimaryColor,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Icon(
                        _subscribersExpanded
                            ? Icons.expand_less
                            : Icons.expand_more,
                        color: onPrimaryColor,
                        size: 20,
                      ),
                    ],
                  ),
                ),
                // Icona + per aggiungere iscritti (solo per Admin)
                Flexible(
                  flex: 3,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    children: [
                      if (_presentCount() != null)
                        _presentCountPill(_presentCount()!),
                      if (widget.capacity != null && widget.capacity! > 0)
                        _capacityPill(
                          widget.subscribersUsers!.length,
                          widget.capacity!,
                        ),
                      if (widget.isAdmin)
                        IconButton(
                          icon: const Icon(
                            Icons.add,
                            color: onPrimaryColor,
                            size: 20,
                          ),
                          onPressed: () => _showAddSubscriberDialog(context),
                          tooltip: 'Aggiungi iscritto',
                        ),
                      if (widget.userRole == 'Admin' &&
                          _hasEnrollmentMismatch())
                        IconButton(
                          icon: const Icon(
                            Icons.sync_problem,
                            color: Colors.red,
                            size: 20,
                          ),
                          onPressed: () => _showCorrectCountDialog(context),
                          tooltip: 'Correggi conteggio iscritti',
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.capacity != null && widget.capacity! > 0) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (widget.subscribersUsers!.length / widget.capacity!).clamp(
                0.0,
                1.0,
              ),
              minHeight: 6,
              backgroundColor: Colors.black12,
              // Rende la barra leggibile dagli screen reader. Il valore
              // resta quello percentuale di default (deve essere numerico);
              // l'informazione sui posti liberi va nella label.
              semanticsLabel:
                  'Capienza corso, ${capacityPillLabel(widget.subscribersUsers!.length, widget.capacity!)}',
              valueColor: AlwaysStoppedAnimation<Color>(
                capacityColor(
                  widget.subscribersUsers!.length,
                  widget.capacity!,
                ),
              ),
            ),
          ),
        ],
        // Lista nomi visibile solo quando espansa.
        if (_subscribersExpanded) ...[
          const SizedBox(height: 6),
          if (widget.subscribersUsers!.isEmpty)
            const Text(
              'Nessun iscritto',
              style: TextStyle(
                color: onPrimaryColor,
                fontStyle: FontStyle.italic,
              ),
            ),
          if (widget.canMarkAttendance && widget.subscribersUsers!.isNotEmpty)
            _buildAttendanceSummary()
          else if (widget.attendanceNotice != null)
            _buildAttendanceNotice(widget.attendanceNotice!),
          ...widget.subscribersUsers!.map((user) {
            if (widget.canMarkAttendance) {
              return _buildAttendanceRow(context, user);
            }
            String displayName = getDisplayName(user);
            return Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _showUserDetails(context, user),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Text(
                          '• $displayName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: onPrimaryColor,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Pulsante di rimozione per admin/trainer
                  if (widget.isAdmin || widget.userRole == 'Trainer')
                    _removeSubscriberButton(context, user),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _removeSubscriberButton(BuildContext context, FitropeUser user) {
    return IconButton(
      icon: const Icon(
        Icons.remove_circle_outline,
        color: Colors.red,
        size: 16,
      ),
      onPressed: () => _showRemoveUserConfirmationDialog(context, user),
      tooltip: 'Rimuovi iscrizione',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(),
    );
  }

  /// Riga fissa sopra l'appello: quanti presenti su quanti iscritti. Altezza
  /// costante anche durante il caricamento (niente salti della card).
  Widget _buildAttendanceNotice(String text) {
    return Padding(
      key: const Key('appello-notice'),
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lock_outline, size: 18, color: onPrimaryColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: onPrimaryColor, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceSummary() {
    final total = widget.subscribersUsers!.length;
    final present = _presentCount();
    final loading = widget.attendanceRecords == null;
    return Padding(
      key: const Key('appello-summary'),
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Row(
        children: [
          const Icon(Icons.fact_check_outlined,
              size: 18, color: SelfCheckInButton.presentColor),
          const SizedBox(width: 6),
          const Text(
            'Appello',
            style: TextStyle(
              color: onPrimaryColor,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              loading
                  ? 'Caricamento presenze…'
                  : '${present ?? 0} su $total presenti',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: const TextStyle(color: onPrimaryColor, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  /// Riga dell'appello: iniziali, nome (tap = dettaglio utente) con una
  /// didascalia sempre riservata, spunta e rimozione. Altezza fissa: la
  /// didascalia "check-in del socio" che arriva col caricamento non la cambia.
  /// Sotto questa larghezza di riga (mobile, o card stretta su desktop) la
  /// spunta diventa un'icona e spariscono le iniziali: il nome ha la
  /// precedenza.
  static const double _compactAttendanceRowWidth = 440;

  Widget _buildAttendanceRow(BuildContext context, FitropeUser user) {
    return LayoutBuilder(
      builder: (context, constraints) => _buildAttendanceRowContent(
        context,
        user,
        compact: constraints.maxWidth < _compactAttendanceRowWidth,
      ),
    );
  }

  Widget _buildAttendanceRowContent(
    BuildContext context,
    FitropeUser user, {
    required bool compact,
  }) {
    final record = widget.attendanceRecords?[user.uid];
    final present = record?.present == true;
    final selfDeclared = present && record?.source == AttendanceSource.self;
    final initials = [user.name, user.lastName]
        .where((part) => part.trim().isNotEmpty)
        .map((part) => part.trim()[0].toUpperCase())
        .join();
    return Container(
      key: Key('appello-row-${user.uid}'),
      // Minimo e non fisso: a testo normale nome + didascalia stanno nei 52
      // px (la didascalia che arriva col caricamento non sposta la riga), con
      // il testo ingrandito dall'accessibilità la riga cresce invece di
      // tagliare.
      constraints: const BoxConstraints(minHeight: 52),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Colors.black12)),
      ),
      child: Row(
        children: [
          if (!compact) ...[
            CircleAvatar(
              radius: 15,
              backgroundColor: present
                  ? SelfCheckInButton.presentColor
                  : Colors.blueGrey.shade100,
              child: Text(
                initials,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: present ? Colors.white : Colors.blueGrey.shade800,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: GestureDetector(
              onTap: () => _showUserDetails(context, user),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      getDisplayName(user),
                      // Su mobile il nome può andare a capo: è l'unico modo
                      // di riconoscere chi stai segnando.
                      maxLines: compact ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: onPrimaryColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    // Riga ad altezza fissa (52): la didascalia che arriva
                    // col caricamento sposta il nome, non la riga.
                    if (selfDeclared)
                      const Text(
                        'check-in del socio',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        // black87: il pannello è bianco al 70% sopra una foto
                        // scura, black54 scendeva sotto il 4.5:1.
                        style: TextStyle(fontSize: 12, color: Colors.black87),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          AttendanceToggle(
            record: record,
            compact: compact,
            semanticsLabel: '${getDisplayName(user)}: '
                '${present ? 'presente' : record != null ? 'assente' : 'non segnato'}',
            // Record non ancora caricati: spunta già al suo posto ma in
            // attesa, così la riga non cambia altezza.
            pending: widget.attendanceRecords == null ||
                widget.pendingAttendanceUids.contains(user.uid),
            onChanged: widget.onToggleAttendance == null
                ? null
                : (present) => widget.onToggleAttendance!(user, present),
          ),
          if (widget.isAdmin || widget.userRole == 'Trainer') ...[
            const SizedBox(width: 6),
            _removeSubscriberButton(context, user),
          ],
        ],
      ),
    );
  }

  Widget _buildWaitlistUsersList(BuildContext context) {
    if (!_subscribersExpanded ||
        widget.waitlistUsers == null ||
        widget.waitlistUsers!.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text(
          'Lista d\'attesa (${widget.waitlistUsers!.length}):',
          style: const TextStyle(
            color: _waitlistColor,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        ...widget.waitlistUsers!.map((user) {
          String displayName = getDisplayName(user);
          return Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => _showUserDetails(context, user),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Text(
                        '• $displayName',
                        style: const TextStyle(
                          color: _waitlistColor,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.isAdmin || widget.userRole == 'Trainer')
                  IconButton(
                    icon: const Icon(
                      Icons.remove_circle_outline,
                      color: Colors.red,
                      size: 16,
                    ),
                    onPressed: () => _removeFromWaitlist(context, user),
                    tooltip: 'Rimuovi dalla lista d\'attesa',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }

  void _removeFromWaitlist(BuildContext context, FitropeUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: backgroundColor,
        title: const Text('Rimuovi dalla lista d\'attesa'),
        content: Text(
          'Sei sicuro di voler rimuovere ${user.name} ${user.lastName} dalla lista d\'attesa di "${widget.title}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              'Annulla',
              style: TextStyle(color: onPrimaryColor),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rimuovi', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (!mounted || !context.mounted) return;

    if (confirmed == true) {
      try {
        await leaveWaitlist(widget.courseId, user.uid);

        if (!mounted || !context.mounted) return;

        SnackBarUtils.showSuccessSnackBar(
          context,
          'Utente rimosso dalla lista d\'attesa',
        );
        widget.onRefresh();
      } catch (e) {
        if (!mounted || !context.mounted) return;

        SnackBarUtils.showErrorSnackBar(
          context,
          'Errore durante la rimozione: ${e.toString()}',
        );
      }
    }
  }

  String getDisplayName(FitropeUser user) {
    // Usa la stessa logica di UserDisplayUtils per coerenza
    // Questa funzione è chiamata solo per admin/trainer (showClickableSubscribers = true)
    String baseName = '${user.name} ${user.lastName}';

    if (user.isAnonymous) {
      return '$baseName - (Anonimo)';
    }
    if (user.isTrialSubscriptionUser) {
      return '$baseName - (Prova)';
    }
    return baseName;
  }

  Widget renderTitle() {
    if (widget.titleStyle != null) {
      return Text(
        widget.title,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        style: widget.titleStyle,
      );
    }

    return Text(
      widget.title,
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.bold,
        shadows: [Shadow(blurRadius: 4, color: Colors.black54)],
      ),
    );
  }

  // Alternativa C: icona associata a ciascuna riga di metadati.
  IconData _iconForMeta(String label) {
    switch (label.toLowerCase()) {
      case 'orario':
        return Icons.schedule;
      case 'trainer':
        return Icons.person_outline;
      case 'tipologia':
        return Icons.fitness_center;
      case 'sala':
        return Icons.meeting_room_outlined;
      case 'iscritti':
        return Icons.groups_outlined;
      default:
        return Icons.info_outline;
    }
  }

  // Converte la description ("Label: valore" per riga) in righe con icona.
  Widget _buildMetadata() {
    final lines = widget.description
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: lines.map((line) {
          final idx = line.indexOf(':');
          final IconData icon;
          final String value;
          if (idx > 0) {
            icon = _iconForMeta(line.substring(0, idx).trim());
            value = line.substring(idx + 1).trim();
          } else {
            icon = Icons.info_outline;
            value = line.trim();
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: Colors.white,
                  shadows: const [Shadow(blurRadius: 4, color: Colors.black54)],
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    value,
                    style: const TextStyle(
                      color: Colors.white,
                      shadows: [Shadow(blurRadius: 4, color: Colors.black54)],
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  // Identità visiva del tipo/tag V2 (o del tipo risolto per i documenti V1).
  CourseTypeStyle get _typeStyle => courseTypeStyleForCourse(widget.course);

  // Badge della tipologia: colore + icona + nome. Il nome c'è sempre perché il
  // colore da solo non basta a distinguerlo dalle tonalità della capienza.
  // Assente se nessun tag del corso è una tipologia registrata: meglio niente
  // che un'etichetta inventata.
  Widget _buildTypeBadge() {
    final label = widget.course.displayTag ??
        (widget.course.resolvedCourseType == CourseType.open
            ? 'Open'
            : 'Personal Trainer');

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: _typeStyle.color,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_typeStyle.icon, size: 13, color: Colors.white),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Pill che mostra i posti liberi, colorata in base alla capienza.
  Widget _capacityPill(int subscribed, int capacity) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: capacityColor(subscribed, capacity),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        capacityPillLabel(subscribed, capacity),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// Presenti da mostrare: conteggio locale se le presenze sono caricate,
  /// altrimenti il marcatore del corso; null = pill nascosta (appello mai
  /// fatto o staff fuori finestra).
  int? _presentCount() {
    if (!widget.showPresentCount) return null;
    final records = widget.attendanceRecords;
    if (records != null) {
      // Solo gli iscritti attuali: chi è stato rimosso dopo l'appello non
      // conta più, come nella lista.
      final subscribers = widget.subscribersUsers;
      if (subscribers == null) {
        return records.values.where((r) => r.present).length;
      }
      return subscribers.where((u) => records[u.uid]?.present == true).length;
    }
    return widget.course.attendance?.presentCount;
  }

  /// Pill compatta "✓ N": nell'header convive con quella dei posti e col
  /// "+", e su un telefono da 360 px "Presenti N" per esteso non ci stava.
  /// Il testo completo resta nell'etichetta accessibile e nel riepilogo
  /// "Appello" della lista aperta.
  Widget _presentCountPill(int count) {
    return Semantics(
      label: 'Presenti $count',
      excludeSemantics: true,
      child: Container(
        key: const Key('present-count-pill'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: SelfCheckInButton.presentColor,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.how_to_reg, size: 13, color: Colors.white),
            const SizedBox(width: 3),
            Text(
              '$count',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Riga azioni del socio: check-in e iscrizione in un Wrap (tra -15' e
  /// l'inizio convivono con "Rimuovi iscrizione"), avvisi a tutta larghezza.
  List<Widget> _buildUserActions() {
    final checkIn = widget.selfCheckInState;
    final notice = checkIn != null && SelfCheckInButton.isNotice(checkIn);
    return [
      SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (checkIn != null && !notice)
              SelfCheckInButton(
                state: checkIn,
                onCheckIn: widget.onSelfCheckIn,
              ),
            renderButtonSubscribe(),
          ],
        ),
      ),
      if (notice)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SelfCheckInButton(state: checkIn),
        ),
    ];
  }

  Widget renderButtonSubscribe() {
    // Etichetta, colori e cliccabilità vengono da `courseActionStyleFor`: la
    // stessa tabella la usa la riga compatta dell'agenda, così i due punti non
    // divergono. Qui resta solo la parte con effetti: il lock `_isProcessing`
    // mentre la callable è in volo.
    final action = courseActionStyleFor(widget.courseState);
    if (action == null) return const SizedBox.shrink();

    return ElevatedButton(
      key: Key('course-action-button-${widget.course.uid}'),
      onPressed: action.enabled && !_isProcessing
          ? () async {
              if (widget.onClickAction != null) {
                setState(() => _isProcessing = true);
                try {
                  await widget.onClickAction!();
                } finally {
                  if (mounted) setState(() => _isProcessing = false);
                }
              }
            }
          : null,
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(action.background),
        minimumSize: WidgetStateProperty.all(Size.zero),
        padding: WidgetStateProperty.all(
          const EdgeInsets.only(top: 10, left: 10, right: 10, bottom: 10),
        ),
        shape: WidgetStateProperty.all<RoundedRectangleBorder>(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      child: Text(action.label, style: TextStyle(color: action.foreground)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // `onTap` deve essere NULL quando non c'è un `onClick`, non una callback
      // che controlla il null al suo interno: con un handler sempre presente
      // questo GestureDetector vince l'arena dei gesti e ingoia i tocchi
      // destinati a un genitore. È così che la tile espandibile del calendario
      // non riusciva più a richiudersi al tocco sulla card.
      onTap: widget.onClick == null ? null : () => widget.onClick!(),
      child: Container(
        decoration: const BoxDecoration(
          color: primaryLightColor,
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // Immagine come sfondo dell'intera card (usa imageKey o il default per tipologia)
            Positioned.fill(
              child: Image.asset(
                CourseImages.getCourseImage(widget.course),
                fit: BoxFit.cover,
                cacheWidth:
                    700, // evita di decodificare l'asset a piena risoluzione
                // Se l'asset non carica, ricadi sull'immagine di default del tipo;
                // se manca anche quella, mostra un fondo scuro coerente (no card "vuota").
                errorBuilder: (context, error, stackTrace) => Image.asset(
                  CourseImages.getDefaultImage(
                    widget.course.resolvedCourseType,
                  ),
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) =>
                      const ColoredBox(color: primaryDarkColor),
                ),
              ),
            ),
            // Scrim scuro per garantire la leggibilità del testo sopra l'immagine
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x8C000000),
                      Color(0x59000000),
                      Color(0xB8000000),
                    ],
                    stops: [0.0, 0.4, 1.0],
                  ),
                ),
              ),
            ),
            // Accento colore della tipologia sul bordo sinistro. Va nello
            // Stack e non come `Border` del Container: un bordo non uniforme
            // non è compatibile con `borderRadius`.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Container(width: 5, color: _typeStyle.color),
            ),
            Padding(
              // `left` maggiore per lasciare respiro all'accento colore.
              padding: const EdgeInsets.only(
                left: 16,
                right: 12,
                top: 12,
                bottom: 12,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Riga 1: Titolo + pulsanti User/Admin allineati a sinistra
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(child: renderTitle()),
                      if (widget.capacity != null &&
                          widget.subscribed != null &&
                          !widget.isAdmin)
                        renderUserButtons(),
                      if (widget.isAdmin) renderAdminButtons(),
                    ],
                  ),
                  // Riga 2: Badge della tipologia reale (dai tags)
                  _buildTypeBadge(),
                  // Riga 3: Metadati con icone (orario, trainer, sala)
                  if (widget.description.trim() != "") _buildMetadata(),
                  // Riga 3: Bottoni iscrizione e check-in
                  if (!widget.isAdmin) ..._buildUserActions(),
                  // Mostra la lista cliccabile degli iscritti se richiesto
                  if (widget.showClickableSubscribers)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _hasEnrollmentMismatch()
                            ? Colors.orange.withValues(alpha: 0.92)
                            : Colors.white.withValues(alpha: 0.70),
                        borderRadius: BorderRadius.circular(8),
                        border:
                            (widget.capacity != null && widget.capacity! > 0)
                                ? Border(
                                    left: BorderSide(
                                      color: capacityColor(
                                        widget.subscribersUsers?.length ??
                                            widget.subscribed ??
                                            0,
                                        widget.capacity!,
                                      ),
                                      width: 4,
                                    ),
                                  )
                                : null,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildClickableSubscribersList(context),
                          _buildWaitlistUsersList(context),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Row renderUserButtons() {
    int waitlistCount = widget.course.waitlist.length;
    return Row(
      children: [
        if (widget.capacity != null && widget.capacity! > 0)
          _capacityPill(widget.subscribed ?? 0, widget.capacity!)
        else
          Text(
            "${widget.subscribed}/${widget.capacity}",
            style: const TextStyle(color: Colors.white),
          ),
        if (waitlistCount > 0)
          Text(
            " +$waitlistCount",
            style: const TextStyle(color: Colors.orange, fontSize: 12),
          ),
        const SizedBox(width: 7.5),
        IconButton(
          icon: const Icon(Icons.people),
          tooltip: 'Vedi iscritti',
          onPressed: showSubscribersDialog,
          color: Colors.white,
          iconSize: 20,
        ),
      ],
    );
  }

  Widget renderAdminButtons() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Wrap(
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          if (widget.onEdit != null)
            IconButton(
              icon: const Icon(Icons.edit, color: tertiaryColor),
              tooltip: 'Modifica corso',
              onPressed: widget.onEdit,
            ),
          if (widget.onDuplicate != null)
            IconButton(
              icon: const Icon(Icons.copy, color: tertiaryColor),
              tooltip: 'Duplica corso',
              onPressed: widget.onDuplicate,
            ),
          if (widget.onDelete != null && widget.userRole == 'Admin')
            IconButton(
              icon: const Icon(Icons.delete, color: Colors.red),
              tooltip: 'Elimina corso',
              onPressed: showDeleteConfirmationDialog,
            ),
        ],
      ),
    );
  }
}

class AddSubscriberDialog extends StatefulWidget {
  final String courseId;
  final String courseName;
  final List<FitropeUser> existingSubscribers;
  final int capacity;

  const AddSubscriberDialog({
    super.key,
    required this.courseId,
    required this.courseName,
    required this.existingSubscribers,
    required this.capacity,
  });

  @override
  State<AddSubscriberDialog> createState() => _AddSubscriberDialogState();
}

class _AddSubscriberDialogState extends State<AddSubscriberDialog> {
  List<FitropeUser> allUsers = [];
  List<FitropeUser> filteredUsers = [];
  TextEditingController searchController = TextEditingController();
  bool isLoading = true;
  String? errorMessage;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    try {
      final users = await getUsers();
      if (!mounted) return;
      setState(() {
        allUsers = users
            .where(
              (user) =>
                  user.isActive &&
                  !widget.existingSubscribers.any((sub) => sub.uid == user.uid),
            )
            .toList();
        filteredUsers = allUsers;
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        errorMessage = 'Errore nel caricamento degli utenti';
        isLoading = false;
      });
    }
  }

  void _filterUsers(String query) {
    setState(() {
      if (query.isEmpty) {
        filteredUsers = allUsers;
      } else {
        filteredUsers = allUsers.where((user) {
          final fullName = '${user.name} ${user.lastName}'.toLowerCase();
          return fullName.contains(query.toLowerCase());
        }).toList();
      }
    });
  }

  Future<void> _addSubscriber(String userId) async {
    try {
      await subscribeToCourse(widget.courseId, userId, force: true);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: backgroundColor,
      title: Text('Aggiungi iscritto a "${widget.courseName}"'),
      content: SizedBox(
        width: 400,
        height: 500,
        child: Column(
          children: [
            // Campo di ricerca
            TextField(
              controller: searchController,
              decoration: const InputDecoration(
                labelText: 'Cerca per nome o cognome',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: _filterUsers,
            ),
            const SizedBox(height: 16),

            // Messaggio di errore
            if (errorMessage != null)
              Container(
                padding: const EdgeInsets.all(8),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  errorMessage!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),

            // Lista utenti
            Expanded(
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : filteredUsers.isEmpty
                      ? const Center(
                          child: Text(
                            'Nessun utente disponibile',
                            style: TextStyle(color: Colors.grey),
                          ),
                        )
                      : ListView.builder(
                          itemCount: filteredUsers.length,
                          itemBuilder: (context, index) {
                            final user = filteredUsers[index];
                            return ListTile(
                              leading: CircleAvatar(
                                child: Text(
                                  '${user.name.isNotEmpty ? user.name[0] : ''}${user.lastName.isNotEmpty ? user.lastName[0] : ''}',
                                ),
                              ),
                              title: Text('${user.name} ${user.lastName}'),
                              subtitle: Text(user.email),
                              trailing: IconButton(
                                icon: const Icon(Icons.add),
                                onPressed: () => _addSubscriber(user.uid),
                                tooltip: 'Aggiungi al corso',
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Chiudi', style: TextStyle(color: onPrimaryColor)),
        ),
      ],
    );
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }
}
