const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const skills = require('./skills.json');

initializeApp({
  credential: cert(require('./serviceAccountKey.json')),
});
const db = getFirestore();

(async () => {
  const batch = db.batch();
  for (const [id, data] of Object.entries(skills)) {
    batch.set(db.collection('skills').doc(id), data);
  }
  await batch.commit();
  console.log('Seeded', Object.keys(skills).length, 'skills');
})();