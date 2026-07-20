// ccr-virtual-profiles.js — gemini terminalinde /model ile Anthropic modeli
// secilebilmesini saglar: claude-* adlari Gemini modellerine eslenir.
//
// Neden gerekli: gemini terminalinde /model listesinde Opus/Sonnet/Haiku
// gorunur ama secince Claude Code "claude-opus-4-8" gonderir; CCR bunu
// tanimaz ve 400 "model_resolution" hatasi verir (DeepSeek/Moonshot
// endpoint'leri bilinmeyen model adini tolere eder, CCR etmez).
// virtualModelProfiles ile ad esleme yapilir:
//   opus/fable/sonnet + claude-opus-4-8/claude-fable-5/claude-sonnet-5 -> gemini-pro-latest
//   haiku + claude-haiku-*                                           -> gemini-flash-latest
//
// TUZAK: ccr core normalizasyonu (Xg) her profilde `id` alanini ZORUNLU tutar;
// id yoksa profil sessizce atlanir. `key` yetmez!
//
// Kullanim: ccr stop && node ccr-virtual-profiles.js && ccr ui --no-open

const Database = require(process.env.APPDATA + '/npm/node_modules/@musistudio/claude-code-router/node_modules/better-sqlite3');
const DB = process.env.APPDATA + '/claude-code-router/config.sqlite';

const db = new Database(DB);
const row = db.prepare("SELECT value_json FROM app_config WHERE key='default'").get();
const cfg = JSON.parse(row.value_json);

cfg.virtualModelProfiles = [
  {
    id: 'claude-strong-via-gemini',          // <- ZORUNLU, yoksa profil dusurulur
    key: 'claude-strong-via-gemini',
    displayName: 'Claude strong (via Gemini Pro)',
    enabled: true,
    match: {
      exactAliases: [
        'claude-opus-4-8', 'claude-opus-4-8[1m]', 'claude-fable-5',
        'claude-sonnet-5', 'claude-sonnet-5[1m]',
        'opus', 'fable', 'sonnet'
      ]
    },
    baseModel: { mode: 'fixed', fixedModel: 'gemini/gemini-pro-latest' },
    materialization: { enabled: true, includeInGatewayModels: true }
  },
  {
    id: 'claude-fast-via-gemini',
    key: 'claude-fast-via-gemini',
    displayName: 'Claude fast (via Gemini Flash)',
    enabled: true,
    match: {
      exactAliases: ['claude-haiku-4-5-20251001', 'claude-haiku-4-5', 'haiku']
    },
    baseModel: { mode: 'fixed', fixedModel: 'gemini/gemini-flash-latest' },
    materialization: { enabled: true, includeInGatewayModels: true }
  }
];

db.prepare("UPDATE app_config SET value_json=?, updated_at=? WHERE key='default'")
  .run(JSON.stringify(cfg), new Date().toISOString());
db.close();
console.log('VIRTUAL PROFILES OK');
