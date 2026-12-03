// Seeds 50 demo students (25 female, 25 male) so the Matches tab has real
// Firestore data to score before every classmate has signed up.
//
// Each student gets a users/{uid} profile and a traits/{uid} match profile in
// the same format the app writes (lib/models/match_profile.dart). The app does
// the scoring, so nothing here duplicates the matching rules.
//
// Emulator:  FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 node seed-demo-students.js --project demo-roommate-finder
// Live:      GOOGLE_APPLICATION_CREDENTIALS=path/to/service-account.json node seed-demo-students.js --project <project-id>
// Remove:    add --clear to delete every demo_ document again.
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';

const args = process.argv.slice(2);
const projectIndex = args.indexOf('--project');
const projectId = projectIndex >= 0 ? args[projectIndex + 1] : process.env.GCLOUD_PROJECT;
const clear = args.includes('--clear');

if (!projectId) {
  console.error('Pass --project <project-id>.');
  process.exit(1);
}

initializeApp({ projectId });
const db = getFirestore();

const CRITERIA = ['sleep', 'cleanliness', 'noise', 'guests', 'study', 'sharing', 'social', 'temperature'];
const WITH_TOLERANCE = new Set(['cleanliness', 'noise', 'guests']);
const PROGRAMS = [
  'Computer Science and Engineering',
  'Electronics Engineering',
  'Industrial Engineering',
  'Mechatronics Engineering',
  'Molecular Biology, Genetics and Bioengineering',
  'Economics',
  'Management',
  'Political Science',
  'Psychology',
  'Visual Arts and Visual Communication Design',
];
const FEMALE_NAMES = [
  'Elif Kaya', 'Zeynep Arslan', 'Aylin Şahin', 'Selin Koç', 'Defne Yıldız',
  'Ece Demir', 'Melis Aksoy', 'Ceren Öztürk', 'İrem Çelik', 'Nehir Aydın',
  'Duru Polat', 'Su Erdem', 'Ada Kurt', 'Beren Güneş', 'Ela Tekin',
  'Lara Doğan', 'Naz Yavuz', 'Derin Özkan', 'Yağmur Şen', 'Asya Kılıç',
  'Mina Aslan', 'Ilgın Uçar', 'Damla Bulut', 'Sena Karaca', 'Buse Toprak',
];
const MALE_NAMES = [
  'Deniz Yılmaz', 'Mehmet Demir', 'Can Öztürk', 'Emre Çelik', 'Burak Aydın',
  'Kaan Arslan', 'Efe Kaya', 'Arda Şahin', 'Mert Koç', 'Ege Yıldız',
  'Alp Aksoy', 'Baran Polat', 'Kerem Erdem', 'Onur Kurt', 'Yusuf Güneş',
  'Cem Tekin', 'Barış Doğan', 'Tuna Yavuz', 'Umut Özkan', 'Ozan Şen',
  'Berk Kılıç', 'Selim Aslan', 'Doruk Uçar', 'Eren Bulut', 'Kuzey Karaca',
];

// Lifestyles the students are spread around, so some pairs score high and
// others fall outside the margin.
const PERSONAS = [
  { sleep: 1.5, cleanliness: 1.5, noise: 1.5, guests: 1.5, study: 4, sharing: 2.5, social: 2.5, temperature: 3 },
  { sleep: 3, cleanliness: 2.5, noise: 2.5, guests: 3, study: 3, sharing: 3, social: 3.5, temperature: 3 },
  { sleep: 4.5, cleanliness: 3.5, noise: 4, guests: 4.5, study: 1.5, sharing: 4, social: 4.5, temperature: 2 },
];
const DEALBREAKERS = ['smoking', 'vaping', 'overnight_guests', 'alcohol'];

// Fixed seed, so every run creates the same students.
let state = 310;
function random() {
  state = (state * 1103515245 + 12345) % 2147483648;
  return state / 2147483648;
}
const clamp = (v) => Math.min(5, Math.max(1, v));
const round2 = (v) => Math.round(v * 100) / 100;

function student(i, sex, name) {
  const persona = PERSONAS[i % PERSONAS.length];
  const traits = {};
  for (const key of CRITERIA) {
    const self = round2(clamp(persona[key] + (random() - 0.5) * 1.6));
    traits[key] = {
      self,
      tolerance: WITH_TOLERANCE.has(key) ? round2(clamp(self + random() * 1.5)) : null,
    };
  }
  const flags = random() < 0.15 ? ['smoking'] : random() < 0.2 ? ['alcohol'] : [];
  const dealbreakers = random() < 0.4 ? [DEALBREAKERS[Math.floor(random() * 3)]] : [];
  const uid = `demo_${sex}_${String(i + 1).padStart(2, '0')}`;
  const summary = {
    name,
    // randomuser.me portraits are sorted by sex, so each photo fits.
    photoUrl: `https://randomuser.me/api/portraits/${sex === 'female' ? 'women' : 'men'}/${i % 100}.jpg`,
    program: PROGRAMS[Math.floor(random() * PROGRAMS.length)],
    year: 1 + Math.floor(random() * 2),
  };
  return {
    uid,
    user: {
      fullName: summary.name,
      sex: sex === 'female' ? 'Female' : 'Male',
      program: summary.program,
      year: summary.year,
      bio: 'Demo student for the matching.',
      photoUrl: summary.photoUrl,
      visible: true,
      questionnaireDone: true,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    },
    traits: { sex, traits, flags, dealbreakers, summary, updatedAt: FieldValue.serverTimestamp() },
  };
}

const students = [
  ...FEMALE_NAMES.map((name, i) => student(i, 'female', name)),
  ...MALE_NAMES.map((name, i) => student(i, 'male', name)),
];

const batch = db.batch();
for (const s of students) {
  if (clear) {
    batch.delete(db.doc(`users/${s.uid}`));
    batch.delete(db.doc(`traits/${s.uid}`));
  } else {
    batch.set(db.doc(`users/${s.uid}`), s.user);
    batch.set(db.doc(`traits/${s.uid}`), s.traits);
  }
}
await batch.commit();
console.log(`${clear ? 'Deleted' : 'Seeded'} ${students.length} demo students in ${projectId}.`);
