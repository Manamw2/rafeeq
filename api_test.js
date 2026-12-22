const fs = require('fs');
const key = process.env.AI_API_KEY;
const model = process.env.AI_MODEL;
const img = fs.readFileSync(process.argv[2]).toString('base64');

const prompt = `Step: ${process.argv[3] || 'Pull the sheet flat across the bed'}.
Correct looks like: ${process.argv[4] || 'The sheet is flat and smooth across the whole mattress'}.
Answer ONLY JSON: {"correct": boolean, "confidence": number between 0 and 1, "hint": "short kind Arabic sentence"}`;

(async () => {
  const t0 = Date.now();
  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
      body: JSON.stringify({
        contents: [{ parts: [{ text: prompt }, { inline_data: { mime_type: 'image/jpeg', data: img } }] }],
        generationConfig: { responseMimeType: 'application/json' },
      }),
    }
  );
  console.log('status', res.status, Date.now() - t0, 'ms');
  console.log(await res.text());
})();