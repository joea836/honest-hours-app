// Overtime and pay calculator. Works it out on this page: nothing is sent or stored.
(function () {
  var form = document.getElementById("calc");
  if (!form) return;
  var out = {
    total: document.getElementById("c-total"),
    basic: document.getElementById("c-basic"),
    basicSum: document.getElementById("c-basic-sum"),
    ot: document.getElementById("c-ot"),
    otSum: document.getElementById("c-ot-sum"),
    otRow: document.getElementById("c-ot-row"),
    brk: document.getElementById("c-brk"),
    brkRow: document.getElementById("c-brk-row"),
    avg: document.getElementById("c-avg"),
    note: document.getElementById("c-note")
  };
  function num(name) {
    var v = parseFloat(String(form.elements[name].value).replace(",", "."));
    return isFinite(v) && v > 0 ? v : 0;
  }
  function money(p) { return "£" + (Math.round(p) / 100).toFixed(2).replace(/\B(?=(\d{3})+(?!\d))/g, ","); }
  function hm(min) { return Math.floor(min / 60) + ":" + ("0" + (min % 60)).slice(-2); }
  function rate(r) { return "£" + r.toFixed(2); }
  function mult(m) { return String(m); }

  function run() {
    var r = num("rate");
    var worked = Math.round(num("hours") * 60 + num("mins"));
    var brk = Math.min(Math.round(num("breaks")), worked);
    var paid = worked - brk;
    var limit = Math.round(num("after") * 60);
    var m = parseFloat(form.elements.mult.value) || 1;
    var basicMin = Math.min(paid, limit), otMin = Math.max(0, paid - limit);
    var basicP = Math.round(basicMin * r * 100 / 60);
    var otP = Math.round(otMin * r * m * 100 / 60);
    out.total.textContent = money(basicP + otP);
    out.basic.textContent = hm(basicMin) + " at " + rate(r);
    out.basicSum.textContent = money(basicP);
    out.otRow.hidden = otMin === 0;
    out.ot.textContent = hm(otMin) + " overtime at " + mult(m) + " × " + rate(r);
    out.otSum.textContent = money(otP);
    out.brkRow.hidden = brk === 0;
    out.brk.textContent = hm(brk) + " unpaid break taken off";
    out.avg.textContent = paid ? money((basicP + otP) * 60 / paid) + " an hour on average" : "";
    out.note.hidden = !(paid && r && (basicP + otP) * 60 / paid < 1271);
  }
  form.addEventListener("input", run);
  form.addEventListener("change", run);
  form.addEventListener("submit", function (e) { e.preventDefault(); run(); });
  run();
})();
