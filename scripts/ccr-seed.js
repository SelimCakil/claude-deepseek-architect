// ccr-seed.js — claude-code-router'a HEADLESS Gemini provider kurulumu (UI gerekmez)
//
// Kullanim:
//   1. npm install -g @musistudio/claude-code-router
//   2. ccr ui --no-open   (bir kez calistir ki config.sqlite olussun), sonra ccr stop
//   3. GEMINI_API_KEY ve GATEWAY_KEY asagiya yaz (veya env'den oku)
//   4. node ccr-seed.js
//   5. ccr ui --no-open   (gateway.config.json'u sqlite'tan uretir)
//
// KRITIK: profile.profiles[].enabled=false birakilmali. true kalirsa ccr
// ~/.claude/settings.json ve ~/.codex/config.toml'u ELE GECIRIR (ana claude
// komutunu kendine yonlendirir; provider silinirse "No available models"
// hatasiyla ANA claude komutu da kirilir).

const Database = require(process.env.APPDATA + '/npm/node_modules/@musistudio/claude-code-router/node_modules/better-sqlite3');
const crypto = require('crypto');

const DB = process.env.APPDATA + '/claude-code-router/config.sqlite';
const GEMINI_KEY = process.env.GEMINI_API_KEY || 'BURAYA_GEMINI_API_KEY';
const GATEWAY_KEY = process.env.CCR_GATEWAY_KEY || ('sk-ccr-' + crypto.randomBytes(32).toString('base64url'));

const db = new Database(DB);
const row = db.prepare("SELECT value_json FROM app_config WHERE key='default'").get();
if (!row) { console.error('app_config/default bulunamadi — once "ccr ui --no-open" calistir'); process.exit(1); }
const cfg = JSON.parse(row.value_json);

cfg.Providers = [{
  id: 'gemini',
  name: 'gemini',
  api_base_url: 'https://generativelanguage.googleapis.com',
  api_key: GEMINI_KEY,
  models: ['gemini-2.5-pro', 'gemini-2.5-flash', 'gemini-pro-latest', 'gemini-flash-latest'],
  capabilities: [
    { type: 'gemini_generate_content', baseUrl: 'https://generativelanguage.googleapis.com', source: 'preset' },
    { type: 'gemini_interactions', baseUrl: 'https://generativelanguage.googleapis.com', source: 'preset' }
  ]
}];

cfg.APIKEY = GATEWAY_KEY;
cfg.APIKEYS = [{ createdAt: new Date().toISOString(), id: 'key-1', key: GATEWAY_KEY, name: 'Gemini Gateway' }];

// Takeover kapat — sistemi cokerten ayar bu
if (cfg.profile) {
  if (Array.isArray(cfg.profile.profiles)) for (const p of cfg.profile.profiles) p.enabled = false;
  if (cfg.profile.claudeCode) cfg.profile.claudeCode.enabled = false;
  if (cfg.profile.codex) { cfg.profile.codex.enabled = false; cfg.profile.codex.cliMiddleware = false; }
}

db.prepare("UPDATE app_config SET value_json=?, updated_at=? WHERE key='default'")
  .run(JSON.stringify(cfg), new Date().toISOString());
db.close();

console.log('SEEDED OK');
console.log('CCR_GATEWAY_KEY=' + GATEWAY_KEY);
console.log('Bu anahtari PowerShell profilindeki/keys dosyanizdaki CCR_GATEWAY_KEY ile ayni yapin.');
