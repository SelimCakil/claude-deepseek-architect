// ccr-virtual-profiles.js — gemini terminalinde /model ile Anthropic modeli
// secilebilmesini saglar: claude-* adlari Gemini modellerine eslenir.
// Ayrica Router.fallback zincirini kurar (kota dolunca oturum olmesin).
//
// Neden gerekli: gemini terminalinde /model listesinde Opus/Sonnet/Haiku
// gorunur ama secince Claude Code "claude-opus-4-8" gonderir; CCR bunu
// tanimaz ve 400 "model_resolution" hatasi verir (DeepSeek/Moonshot
// endpoint'leri bilinmeyen model adini tolere eder, CCR etmez).
//
// TUZAK 1: ccr core normalizasyonu her profilde `id` alanini ZORUNLU tutar;
// id yoksa profil SESSIZCE atlanir. `key` yetmez!
// TUZAK 2: Claude Code model adini bazen "Fusion/" onekiyle gonderir; her iki
// formu da eslemek gerekir, yoksa ayni 400 model_resolution hatasi doner.
//
// Kullanim: ccr stop && node scripts/ccr-virtual-profiles.js && ccr ui --no-open

const path = require('path');
const CCR_ROOT = path.join(process.env.APPDATA, 'npm', 'node_modules', '@musistudio', 'claude-code-router');
const Database = require(path.join(CCR_ROOT, 'node_modules', 'better-sqlite3'));
const DB = path.join(process.env.APPDATA, 'claude-code-router', 'config.sqlite');

// Claude Code bazen "Fusion/" onekiyle gonderir; her iki formu da esle.
const withFusion = (names) => names.flatMap(n => [n, `Fusion/${n}`, `fusion/${n}`]);

// ── MODEL MERDIVENI — /model ile secilen ad neye gider ──────────────────────
//   opus / fable  -> gemini-pro-latest         (en guclu; GUNLUK KOTA DAR)
//   sonnet        -> gemini-flash-latest       (orta; gunluk surucu)
//   haiku         -> gemini-flash-lite-latest  (hizli/ucuz)
//
// Neden uc kademe: eskiden sonnet de Pro'ya gidiyordu. Pro'nun gunluk istek
// limiti (Tier 1'de 250 RPD) dolunca sonnet de 429 veriyordu — yani "guclu"
// modelin kotasi bitince "orta" model de kirikti. Artik yalniz opus/fable
// Pro'ya gider; Pro kapaliyken sonnet ve haiku calisir durumda kalir.
const STRONG = withFusion([
  'claude-opus-4-8', 'claude-opus-4-8[1m]',
  'claude-fable-5',
  'opus', 'fable',
]);

const MID = withFusion([
  'claude-sonnet-5', 'claude-sonnet-5[1m]', 'sonnet',
]);

const FAST = withFusion([
  'claude-haiku-4-5-20251001', 'claude-haiku-4-5', 'haiku',
]);

const db = new Database(DB);
const row = db.prepare("SELECT value_json FROM app_config WHERE key='default'").get();
if (!row) { console.error('app_config/default bulunamadi — once ccr-seed.js calistir'); process.exit(1); }
const cfg = JSON.parse(row.value_json);

cfg.virtualModelProfiles = [
  {
    id: 'claude-strong-via-gemini',          // <- ZORUNLU, yoksa profil dusurulur
    key: 'claude-strong-via-gemini',
    displayName: 'Claude strong (via Gemini Pro)',
    enabled: true,
    match: { exactAliases: STRONG },
    baseModel: { mode: 'fixed', fixedModel: 'gemini/gemini-pro-latest' },
    materialization: { enabled: true, includeInGatewayModels: true }
  },
  {
    id: 'claude-mid-via-gemini',
    key: 'claude-mid-via-gemini',
    displayName: 'Claude mid (via Gemini Flash)',
    enabled: true,
    match: { exactAliases: MID },
    baseModel: { mode: 'fixed', fixedModel: 'gemini/gemini-flash-latest' },
    materialization: { enabled: true, includeInGatewayModels: true }
  },
  {
    id: 'claude-fast-via-gemini',
    key: 'claude-fast-via-gemini',
    displayName: 'Claude fast (via Gemini Flash Lite)',
    enabled: true,
    match: { exactAliases: FAST },
    baseModel: { mode: 'fixed', fixedModel: 'gemini/gemini-flash-lite-latest' },
    materialization: { enabled: true, includeInGatewayModels: true }
  }
];

// ── FALLBACK ZINCIRI ────────────────────────────────────────────────────────
// Pro'nun gunluk istek limiti (Tier 1'de 250 RPD) oturumun ORTASINDA dolabilir.
// CCR'in varsayilani `mode:"off"` gelir; kapali oldugunda bu, Claude Code'un
// is ortasinda 429 ile olmesi demektir.
// model-chain modu: birincil model hata verirse zincirdeki bir sonrakine duser.
// Boylece /model opus ile calisirken Pro tukenirse oturum Flash'la DEVAM eder.
//
// mode degerleri (ccr bundle'indan): "off" | "retry" | "model-chain"
// models: "provider/model" formatinda ve Providers[].models icinde TANIMLI
//         olmali; degilse CCR girdiyi SESSIZCE listeden duser.
// NOT: virtualModelProfiles[].baseModel yalniz "fixed"/"request" destekler —
//      zincir oraya yazilmaz, Router seviyesine yazilir.
cfg.Router = cfg.Router || {};
cfg.Router.fallback = {
  mode: 'model-chain',
  models: ['gemini/gemini-flash-latest', 'gemini/gemini-flash-lite-latest'],
  retryCount: 1
};

db.prepare("UPDATE app_config SET value_json=?, updated_at=? WHERE key='default'")
  .run(JSON.stringify(cfg), new Date().toISOString());
db.close();
console.log('VIRTUAL PROFILES OK');
console.log('FALLBACK: pro -> flash -> flash-lite (model-chain)');
