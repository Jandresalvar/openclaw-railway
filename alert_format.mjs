// Rediseño de la alerta (Job 2). Valida el CONTENIDO del ultimo run de cada reporte,
// no solo la entrega. Lee por env: MONDAY (OK/FAIL), ANDRES_RUNS y ESTEBAN_RUNS
// (salida JSON de `cron runs --id <job> --limit 1 --json`). Imprime el mensaje de alerta.

const nyDate = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'America/New_York', year: 'numeric', month: '2-digit', day: '2-digit',
});
const todayNY = nyDate.format(new Date());
const [Y, M, D] = todayNY.split('-');
const FECHA = `${D}/${M}/${Y}`;

function analyze(runsJson, name) {
  try {
    const i = String(runsJson).indexOf('{');
    if (i < 0) return { status: '❌ no se pudo verificar (sin datos)', ok: false };
    const d = JSON.parse(String(runsJson).slice(i));
    const r = (d.entries || [])[0];
    if (!r) return { status: '❌ sin corridas registradas', ok: false };

    const delivered = r.delivered === true && r.deliveryStatus === 'delivered';
    const runDay = r.runAtIso ? nyDate.format(new Date(r.runAtIso)) : '';
    const isToday = runDay === todayNY;

    const s = String(r.summary || '');
    const startsOk = s.trimStart().startsWith(`Hola ${name},`);
    const campaigns = (s.match(/📋 \*Campaña/g) || []).length;
    const badPhrase = /no est[aá] disponible|no se pudo|no final summary|tool run finished|HTTP_CODE|requires a (paired|sandbox)|undefined/i.test(s);
    const contentOk = startsOk && campaigns >= 1 && !badPhrase;

    if (!delivered) return { status: '❌ NO entregado', ok: false };
    if (!isToday) return { status: '⚠️ entregado pero de una fecha anterior (revisar)', ok: false };
    if (!contentOk) return { status: '⚠️ entregado pero CONTENIDO inválido (revisar)', ok: false };
    return { status: `✅ entregado y correcto (${campaigns} campañas)`, ok: true };
  } catch (e) {
    return { status: '❌ no se pudo verificar', ok: false };
  }
}

const A = analyze(process.env.ANDRES_RUNS || '', 'Andrés');
const E = analyze(process.env.ESTEBAN_RUNS || '', 'Esteban');
const mondayOk = (process.env.MONDAY || 'FAIL') === 'OK';
const allOk = A.ok && E.ok && mondayOk;

let msg;
if (allOk) {
  msg = `✅ Reportes OK — ${FECHA}\n• Andrés (+1 305 570 7715): ${A.status}\n• Esteban (+57 314 285 1501): ${E.status}\n• Monday.com API: OK ✅`;
} else {
  msg = `⚠️ *Alerta: Reporte diario* — ${FECHA}\n• Andrés (+1 305 570 7715): ${A.status}\n• Esteban (+57 314 285 1501): ${E.status}\n• Monday.com API: ${mondayOk ? 'OK ✅' : 'ERROR ❌'}\nRevisa el número principal y los logs para más detalles.`;
}
process.stdout.write(msg);
