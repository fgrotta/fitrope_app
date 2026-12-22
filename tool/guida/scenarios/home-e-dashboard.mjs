// Guida: assets/guida/home-e-dashboard.md
import { daysFromNow } from '../lib/firestore.mjs';

export default async function (g, { db }) {
  // Col seed le card Admin della Home sono vuote: qualche caso per riempirle.
  // Mario: certificato scaduto, abbonamento in scadenza tra 12 giorni.
  await db.patch('users/mensile-test', {
    certificatoScadenza: daysFromNow(-5),
    fineIscrizione: daysFromNow(12, 23),
  });
  // Alba: certificato in scadenza e regolamento mai accettato, con un corso
  // lunedì prossimo (sempre entro 7 giorni).
  await db.patch('users/abbonato-test', {
    certificatoScadenza: daysFromNow(9),
    regolamentoAccettatoIl: null,
    courses: ['open-lun'],
  });
  // Pia: prova valida, prenotata per lunedì.
  await db.patch('users/prova-test', {
    fineIscrizione: daysFromNow(20, 23),
    courses: ['open-lun'],
  });

  // Storico ripetibile a qualunque ora: quattro lezioni nel periodo
  // (una oltre i 150 giorni del calendario), una troppo vecchia e una futura.
  for (const [id, days] of [
    ['oggi-open-am', -181], ['oggi-hyrox', -179], ['oggi-heymamma', -90],
    ['oggi-pt', 1], ['oggi-open-pm', -7], ['oggi-hyrox-pm', -1],
  ]) {
    await db.patch(`courses/${id}`, {
      startDate: daysFromNow(days, 12),
      endDate: daysFromNow(days, 13),
    });
  }

  await g.login();
  await g.waitText('Certificati medici da verificare');
  await g.settle(2000);
  await g.shot('01-home-scadenze');
  await g.scroll(500);
  await g.shot('02-home-prove-regolamento');

  await g.goTab('Dashboard');
  await g.waitText('Dashboard analisi');
  const corsi = g.button('Corsi (ultimi 180 giorni) 4');
  await g.waitFor(corsi);
  await g.settle(2000);
  const inScadenza = g.page.getByRole('button', { name: /^Abbonamenti in scadenza \(prossimi 30 gg\)/ });
  await g.shot('03-dashboard', { highlight: g.page.getByRole('button', { name: /^Clienti con abbonamento attivo/ }) });
  await g.scroll(700);
  await g.shot('03-corsi', { highlight: corsi });
  await g.tap(inScadenza);
  await g.dump('drawer');
  await g.shot('04-elenco-csv', { highlight: 'Esporta in CSV' });
}
