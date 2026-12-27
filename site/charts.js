(function () {
  document.documentElement.className += ' js';
  var charts = document.querySelectorAll('.chart');
  for (var c = 0; c < charts.length; c++) plot(charts[c]);

  // The legend switches an engine off, and pointing at a program or a run (a
  // row, a spoke, a band, or the nearest dot) shows its numbers.
  function plot(chart) {
    var svg = chart.querySelector('.scroll > svg');
    if (!svg) return;
    var keys = chart.querySelectorAll('.key');
    for (var k = 0; k < keys.length; k++) {
      (function (key) {
        key.addEventListener('click', function () {
          var off = key.className === 'key';
          key.className = off ? 'key off' : 'key';
          key.setAttribute('aria-pressed', off ? 'false' : 'true');
          var name = key.getAttribute('data-name');
          var gs = svg.querySelectorAll('g.s');
          for (var i = 0; i < gs.length; i++) {
            if (gs[i].getAttribute('data-name') === name) gs[i].setAttribute('class', off ? 's off' : 's');
          }
        });
      })(keys[k]);
    }

    var tip = document.createElement('div');
    tip.className = 'tip';
    chart.appendChild(tip);
    var pts = svg.querySelectorAll('.pt');
    var now = null;

    function nearest(ev) {
      var m = svg.getScreenCTM().inverse(), best = null, least = 14;
      var x = ev.clientX * m.a + m.e, y = ev.clientY * m.d + m.f;
      for (var i = 0; i < pts.length; i++) {
        var d = Math.sqrt(Math.pow(pts[i].getAttribute('data-x') - x, 2) + Math.pow(pts[i].getAttribute('data-y') - y, 2));
        if (d < least) { least = d; best = pts[i]; }
      }
      return best;
    }

    function hide() {
      if (now) now.classList.remove('on');
      now = null;
      tip.style.display = 'none';
    }

    function show(ev) {
      var el = pts.length ? nearest(ev) : ev.target.closest('.spot');
      if (!el) return hide();
      if (el !== now) {
        if (now) now.classList.remove('on');
        now = el;
        el.classList.add('on');
        tip.textContent = '';
        var head = document.createElement('div');
        head.className = 'tip-d';
        head.textContent = el.getAttribute('data-title');
        tip.appendChild(head);
        el.getAttribute('data-vals').split('|').forEach(function (pair) {
          var at = pair.indexOf('='), row = document.createElement('div');
          row.className = 'tip-r';
          [['n', pair.slice(0, at)], ['v', pair.slice(at + 1)]].forEach(function (c) {
            var span = document.createElement('span');
            span.className = c[0];
            span.textContent = c[1];
            row.appendChild(span);
          });
          tip.appendChild(row);
        });
        tip.style.display = 'block';
      }
      var box = chart.getBoundingClientRect();
      var left = ev.clientX - box.left + 14, top = ev.clientY - box.top + 14;
      if (left + tip.offsetWidth > box.width - 6) left = Math.max(6, left - 28 - tip.offsetWidth);
      if (top + tip.offsetHeight > box.height - 6) top = Math.max(6, top - 28 - tip.offsetHeight);
      tip.style.left = left + 'px';
      tip.style.top = top + 'px';
    }

    svg.addEventListener('pointermove', show);
    svg.addEventListener('pointerdown', show);
    svg.addEventListener('pointerleave', hide);
  }
})();
