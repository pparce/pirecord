/// Página `/connetti`: un QR para que el móvil se conecte a este servidor.
///
/// El QR lleva `NVS1:` + base64url(JSON `{"r": "wss://…/relay", "c": código}`): la
/// dirección del reenvío y, en un servidor solo con invitación, el código de
/// administrador (así ese móvil queda como administrador). El código lo escribe en la
/// página quien despliega el servidor; no viaja nunca en una URL.
library;

import 'dart:convert';

import 'package:qr/qr.dart';

/// Contenido del QR.
String serverLinkPayload(String relayUrl, {String? adminCode}) =>
    'NVS1:${base64Url.encode(utf8.encode(jsonEncode({'r': relayUrl, 'c': ?adminCode})))}';

/// El QR de [data] como SVG (módulos negros sobre blanco, con margen).
String qrSvg(String data) {
  final image = QrImage(
    QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M),
  );
  const margin = 4;
  final n = image.moduleCount;
  final size = n + margin * 2;
  final path = StringBuffer();
  for (var r = 0; r < n; r++) {
    for (var c = 0; c < n; c++) {
      if (image.isDark(r, c))
        path.write('M${c + margin} ${r + margin}h1v1h-1z');
    }
  }
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $size $size" '
      'shape-rendering="crispEdges"><rect width="$size" height="$size" fill="#fff"/>'
      '<path d="$path" fill="#000"/></svg>';
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// La página. [open]: servidor sin `ADMIN_CODE` (el QR sale sin pedir nada).
String connectPage({
  required String relayUrl,
  required bool open,
  required bool hasWeb,
}) =>
    '''<!DOCTYPE html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>Pirecord · Collega il telefono</title>
<style>
  :root { color-scheme: light dark; --bg:#f6f6f4; --surface:#fff; --text:#17181c; --muted:#6b6e76;
          --border:#e3e3df; --accent:#3d63d9; --danger:#c8372d; }
  @media (prefers-color-scheme: dark) {
    :root { --bg:#0f1013; --surface:#17181c; --text:#f2f3f5; --muted:#8e919a;
            --border:#2a2c33; --accent:#9db8ff; --danger:#ff8a80; }
  }
  * { box-sizing: border-box; }
  body { margin:0; min-height:100vh; display:flex; align-items:center; justify-content:center;
         background:var(--bg); color:var(--text); padding:24px;
         font:15px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", Inter, Roboto, sans-serif; }
  main { width:100%; max-width:420px; background:var(--surface); border:1px solid var(--border);
         border-radius:20px; padding:28px; }
  .eyebrow { font-size:12px; letter-spacing:.5px; text-transform:uppercase; color:var(--accent); }
  h1 { font-size:24px; line-height:1.25; font-weight:600; margin:8px 0 10px; letter-spacing:-.3px; }
  p { margin:0 0 14px; color:var(--muted); font-size:14px; }
  ol { margin:0 0 18px; padding-left:20px; color:var(--muted); font-size:14px; }
  b { color:var(--text); font-weight:600; }
  code { font-size:13px; word-break:break-all; color:var(--text); }
  #qr { background:#fff; border-radius:14px; padding:10px; margin:6px 0 16px; }
  #qr svg { display:block; width:100%; height:auto; }
  input { width:100%; padding:12px 14px; border-radius:12px; border:1px solid var(--border);
          background:var(--bg); color:var(--text); font:inherit; margin-bottom:10px; }
  button { width:100%; padding:12px; border-radius:12px; border:0; background:var(--accent);
           color:#fff; font:inherit; font-weight:600; cursor:pointer; }
  @media (prefers-color-scheme: dark) { button { color:#0f1013; } }
  button:disabled { opacity:.6; cursor:default; }
  .error { color:var(--danger); font-size:13px; min-height:1em; margin:0 0 10px; }
  .foot { margin-top:18px; font-size:13px; }
  .foot a { color:var(--accent); }
  [hidden] { display:none !important; }
</style>
</head>
<body>
<main>
  <div class="eyebrow">Server di inoltro</div>
  <h1>Collega il telefono a questo server</h1>
  <form id="ask"${open ? ' hidden' : ''}>
    <p>Questo server è <b>solo su invito</b>. Scrivi il codice amministratore
       (<code>ADMIN_CODE</code>, nelle variabili del servizio): il telefono che legge il codice
       diventa l'amministratore.</p>
    <input id="code" type="password" autocomplete="off" placeholder="Codice amministratore" required>
    <div class="error" id="err"></div>
    <button id="go" type="submit">Mostra il codice</button>
  </form>
  <div id="show" hidden>
    <ol>
      <li>Sul telefono apri Pirecord › <b>Impostazioni</b> › <b>Collega un dispositivo</b>
          (o <b>Internet</b> › <b>Scansiona il QR del server</b>) e inquadra questo codice.</li>
      <li>Poi, sul computer, apri Pirecord: il telefono inquadra il suo codice e i dispositivi
          si sincronizzano anche fuori casa.</li>
    </ol>
    <div id="qr"></div>
    <p>Indirizzo: <code>${_esc(relayUrl)}</code></p>
    <p id="adminNote" hidden>Il codice contiene la chiave da amministratore: non mostrarlo a
       nessun altro. Gli altri si invitano dall'app (Impostazioni › Persone).</p>
  </div>
  ${hasWeb ? '<p class="foot">Oppure usa le note nel browser: <a href="/">apri Pirecord</a>.</p>' : ''}
</main>
<script>
(() => {
  const ask = document.getElementById('ask'), show = document.getElementById('show');
  const err = document.getElementById('err'), go = document.getElementById('go');
  async function load(code) {
    const r = await fetch('/connetti/qr', {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({code: code || ''}),
    });
    if (r.status === 401) throw new Error('Codice non valido.');
    if (r.status === 429) throw new Error('Troppi tentativi: riprova tra qualche minuto.');
    if (!r.ok) throw new Error('Errore del server (' + r.status + ').');
    document.getElementById('qr').innerHTML = await r.text();
    document.getElementById('adminNote').hidden = !code;
    ask.hidden = true; show.hidden = false;
  }
  ask.addEventListener('submit', async (e) => {
    e.preventDefault(); err.textContent = ''; go.disabled = true;
    try { await load(document.getElementById('code').value.trim()); }
    catch (x) { err.textContent = x.message; }
    finally { go.disabled = false; }
  });
  if (${open ? 'true' : 'false'}) load('').catch((x) => { ask.hidden = false; err.textContent = x.message; });
})();
</script>
</body>
</html>
''';
