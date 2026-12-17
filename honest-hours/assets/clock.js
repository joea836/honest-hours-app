// The example clock ticks like the app: £12.71 an hour, 30 minutes of break taken off.
(function () {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  var start = Date.now(), base = 4 * 3600 + 12 * 60 + 11, rate = 12.71, brk = 30 * 60;
  var hm = document.getElementById("hm"), s = document.getElementById("s"), money = document.getElementById("money");
  function pad(n) { return (n < 10 ? "0" : "") + n; }
  setInterval(function () {
    var t = base + Math.floor((Date.now() - start) / 1000);
    hm.textContent = pad(Math.floor(t / 3600)) + ":" + pad(Math.floor(t / 60) % 60);
    s.textContent = pad(t % 60);
    money.textContent = "£" + (Math.round((t - brk) * rate / 36) / 100).toFixed(2);
  }, 1000);
})();
