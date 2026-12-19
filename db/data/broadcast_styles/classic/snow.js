// Падающий снег для зимних заставок. Подключение:
// <script src="snow.js" data-count="180" data-z="1"></script>
// data-count — сколько снежинок, data-z — слой (выше или ниже текста).
(function () {
  const me = document.currentScript;
  const count = +(me && me.dataset.count) || 180;
  const W = document.documentElement.clientWidth || 1920;
  const H = document.documentElement.clientHeight || 1080;
  const c = document.createElement("canvas");
  c.width = W; c.height = H;
  c.style.cssText = "position:absolute;left:0;top:0;pointer-events:none;z-index:" + ((me && me.dataset.z) || 1);
  document.body.appendChild(c);
  const ctx = c.getContext("2d");
  const rnd = (a, b) => a + Math.random() * (b - a);
  const flakes = Array.from({ length: count }, () => {
    const r = rnd(.8, 3.6);
    return { x: rnd(0, W), y: rnd(0, H), r, v: r * rnd(.25, .45), a: rnd(.35, .9), p: rnd(0, 6.28), s: rnd(.004, .012) };
  });
  let last = performance.now();
  function frame(now) {
    const dt = Math.min(50, now - last) / 16.7; last = now;
    ctx.clearRect(0, 0, W, H);
    for (const f of flakes) {
      f.p += f.s * dt;
      f.y += f.v * dt;
      f.x += Math.sin(f.p) * .5 * dt;
      if (f.y > H + 5) { f.y = -5; f.x = rnd(0, W); }
      ctx.globalAlpha = f.a;
      ctx.beginPath(); ctx.arc(f.x, f.y, f.r, 0, 6.283); ctx.fillStyle = "#f4f8ff"; ctx.fill();
    }
    requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);
})();
