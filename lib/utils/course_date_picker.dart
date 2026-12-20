/// Ultimo giorno selezionabile nel calendario di creazione/modifica corsi.
DateTime latestSelectableCourseDate(DateTime now) {
  return DateTime(now.year + 1, now.month, now.day + 180);
}
