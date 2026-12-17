// Honest Hours free calculators. All sums are done on this page: nothing is sent or stored.
(function () {
  function num(v) {
    var n = parseFloat(String(v).replace(",", "."));
    return isFinite(n) && n > 0 ? n : 0;
  }
  function money(p) { return "£" + (Math.round(p) / 100).toFixed(2).replace(/\B(?=(\d{3})+(?!\d))/g, ","); }
  function hm(min) { min = Math.round(min); return Math.floor(min / 60) + ":" + ("0" + (min % 60)).slice(-2); }
  function dec(min) { return (Math.round(min / 60 * 100) / 100).toString(); }
  function toMin(t) {
    var m = /^(\d{1,2}):?(\d{2})$/.exec(String(t).trim());
    if (!m) return null;
    var h = +m[1], mm = +m[2];
    return h < 24 && mm < 60 ? h * 60 + mm : null;
  }
  function wire(form, run) {
    form.addEventListener("input", run);
    form.addEventListener("change", run);
    form.addEventListener("submit", function (e) { e.preventDefault(); run(); });
    run();
  }
  function $(id) { return document.getElementById(id); }

  // Hours worked calculator: one row per day, start, finish and unpaid break.
  var hc = $("hours-calc");
  if (hc) {
    wire(hc, function () {
      var total = 0, rows = hc.querySelectorAll("[data-day]");
      rows.forEach(function (row) {
        var s = toMin(row.querySelector("[name$=start]").value);
        var f = toMin(row.querySelector("[name$=finish]").value);
        var b = num(row.querySelector("[name$=brk]").value);
        var outEl = row.querySelector("output");
        if (s === null || f === null) { outEl.textContent = "–"; return; }
        var len = f - s;
        if (len <= 0) len += 1440; // shift past midnight counts as one shift
        var paid = Math.max(0, len - Math.round(b));
        total += paid;
        outEl.textContent = hm(paid);
      });
      $("hc-total").textContent = hm(total);
      $("hc-dec").textContent = dec(total) + " hours in decimal";
      var r = num(hc.elements.rate.value);
      $("hc-pay").hidden = !r;
      $("hc-pay").textContent = r ? money(Math.round(total * r * 100 / 60)) + " at " + "£" + r.toFixed(2) + " an hour, before tax" : "";
    });
  }

  // Minutes to decimal hours, both ways.
  var dc = $("dec-calc");
  if (dc) {
    wire(dc, function () {
      var min = Math.round(num(dc.elements.h.value) * 60 + num(dc.elements.m.value));
      $("dc-out").textContent = (Math.round(min / 60 * 100) / 100).toFixed(2);
      $("dc-sum").textContent = hm(min) + " = " + Math.floor(min / 60) + " + " + (min % 60) + " ÷ 60";
      var d = num(dc.elements.d.value);
      $("dc-back").textContent = hm(d * 60);
    });
  }

  // Holiday for irregular-hours and part-year workers: 12.07% of hours worked.
  var hp = $("hol-calc");
  if (hp) {
    wire(hp, function () {
      var min = Math.round(num(hp.elements.h.value) * 60 + num(hp.elements.m.value));
      var accr = min * 0.1207;
      $("hp-hours").textContent = hm(accr);
      $("hp-sum").textContent = hm(min) + " worked × 12.07% = " + (Math.round(accr / 60 * 100) / 100).toFixed(2) + " hours";
      var pay = num(hp.elements.pay.value);
      $("hp-rolled-row").hidden = !pay;
      $("hp-rolled").textContent = money(Math.round(pay * 100 * 0.1207));
      $("hp-rolled-sum").textContent = money(Math.round(pay * 100)) + " × 12.07%";
    });
  }
})();
