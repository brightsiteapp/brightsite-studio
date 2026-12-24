// Small vector drawings for the public pages. One file, so the UK and US pages always match.
// Each drawing only moves while it is on screen; the styles and movement are in friendly.css.
(function () {
  var bg = '<circle class="bg" cx="32" cy="32" r="30"/>';
  function svg(inner, cls) { return '<svg class="fx ' + (cls || '') + '" viewBox="0 0 64 64" aria-hidden="true" focusable="false">' + bg + inner + '</svg>'; }
  var ART = {
    design: '<rect class="w" x="15" y="18" width="34" height="27" rx="5"/><path class="l draw" pathLength="1" d="M21 37c5-12 9 6 13-4s5-3 8-5"/><circle class="r pop" cx="22" cy="25" r="2.6"/><circle class="y pop d1" cx="30" cy="25" r="2.6"/><circle class="g pop d2" cx="38" cy="25" r="2.6"/>',
    phone: '<g class="sway"><rect class="w" x="21" y="13" width="22" height="38" rx="6"/><rect class="p wide" x="26" y="20" width="12" height="8" rx="2"/><rect class="b wide d1" x="26" y="32" width="12" height="3" rx="1.5"/><rect class="p wide d2" x="26" y="38" width="8" height="3" rx="1.5"/></g>',
    chat: '<path class="w bob" d="M16 21a6 6 0 0 1 6-6h20a6 6 0 0 1 6 6v13a6 6 0 0 1-6 6H31l-9 8v-8a6 6 0 0 1-6-6z"/><circle class="b blink" cx="25" cy="28" r="2.6"/><circle class="b blink d1" cx="32" cy="28" r="2.6"/><circle class="b blink d2" cx="39" cy="28" r="2.6"/>',
    bars: '<rect class="p grow" x="17" y="34" width="7" height="13" rx="2.5"/><rect class="b grow d1" x="28" y="27" width="7" height="20" rx="2.5"/><rect class="y grow d2" x="39" y="18" width="7" height="29" rx="2.5"/>',
    search: '<rect class="w" x="14" y="17" width="33" height="26" rx="5"/><rect class="p" x="20" y="24" width="18" height="3" rx="1.5"/><rect class="p" x="20" y="31" width="12" height="3" rx="1.5"/><g class="look"><circle class="w" cx="39" cy="36" r="8"/><path class="l" d="m45 42 6 6"/></g>',
    server: '<rect class="w" x="16" y="17" width="32" height="13" rx="4.5"/><rect class="w" x="16" y="34" width="32" height="13" rx="4.5"/><circle class="g blink" cx="23" cy="23.5" r="2.4"/><circle class="g blink d2" cx="23" cy="40.5" r="2.4"/><path class="l" d="M32 23.5h9M32 40.5h9"/>',
    shield: '<path class="b bob" d="M32 13c5 4 10 5 15 5 0 15-4 25-15 32-11-7-15-17-15-32 5 0 10-1 15-5z"/><path class="wl draw" pathLength="1" d="m25 32 5 5 10-11"/>',
    update: '<g class="spin"><path class="l" d="M46 27a15 15 0 0 0-27-3M18 37a15 15 0 0 0 27 3"/><path class="l" d="M18 16v8h8M46 48v-8h-8"/></g><circle class="y pop" cx="32" cy="32" r="4.5"/>',
    heart: '<path class="r bob" d="M32 48C20 39 15 33 15 26a8.5 8.5 0 0 1 17-3 8.5 8.5 0 0 1 17 3c0 7-5 13-17 22z"/><path class="wl" d="M21 26a4 4 0 0 1 4-4"/>',
    mail: '<rect class="w" x="14" y="21" width="36" height="25" rx="5"/><path class="p flap" d="M16 23h32L32 36z"/><circle class="r pop d1" cx="49" cy="21" r="5"/>',
    gift: '<g class="bob"><path class="r" d="M32 24c-10 1-13-9-7-10 4-.6 6 5 7 10zM32 24c10 1 13-9 7-10-4-.6-6 5-7 10z"/></g><rect class="w" x="17" y="30" width="30" height="18" rx="3"/><rect class="b" x="14" y="23" width="36" height="8" rx="3"/><path class="l" d="M32 31v17"/>',
    calendar: '<rect class="w" x="15" y="18" width="34" height="30" rx="6"/><path class="l" d="M15 27h34M24 14v7M40 14v7"/><path class="l draw" pathLength="1" d="m25 37 5 5 10-9"/>',
    star: '<path class="y sway" d="m32 14 5 11 12 1-9 8 3 12-11-6-11 6 3-12-9-8 12-1z"/><circle class="b pop" cx="49" cy="17" r="2.6"/><circle class="r pop d2" cx="15" cy="44" r="2.4"/>',
    coins: '<ellipse class="y pop" cx="32" cy="45" rx="13" ry="5"/><ellipse class="y pop d1" cx="32" cy="38" rx="13" ry="5" stroke="#fff" stroke-width="2"/><ellipse class="y pop d2" cx="32" cy="31" rx="13" ry="5" stroke="#fff" stroke-width="2"/><ellipse class="y pop d3" cx="32" cy="24" rx="13" ry="5" stroke="#fff" stroke-width="2"/>',
    share: '<path class="l draw" pathLength="1" d="M23 32 41 21M23 32l18 11"/><circle class="b bob" cx="21" cy="32" r="6"/><circle class="y pop d1" cx="43" cy="20" r="5"/><circle class="g pop d2" cx="43" cy="44" r="5"/>',
    doc: '<path class="w" d="M20 13h17l9 9v25a4 4 0 0 1-4 4H20a4 4 0 0 1-4-4V17a4 4 0 0 1 4-4z"/><rect class="p wide" x="23" y="25" width="16" height="3" rx="1.5"/><rect class="p wide d1" x="23" y="32" width="16" height="3" rx="1.5"/><path class="l draw d2" pathLength="1" d="M23 43c3-5 5 3 8-1s4 1 7-1"/>',
    cookie: '<g class="sway"><path fill="#E9B872" d="M32 14a18 18 0 1 0 18 19c-4 1-7-2-7-5-5 1-9-3-8-7-3 0-4-3-3-7z"/><circle fill="#8A5A2B" cx="26" cy="27" r="2.600"/><circle fill="#8A5A2B" cx="24" cy="38" r="2.600"/><circle fill="#8A5A2B" cx="35" cy="35" r="2.600"/><circle fill="#8A5A2B" cx="36" cy="44" r="2.200"/></g>'
  };
  // The bits that sit on the three "How it works" pictures
  var STEPS = [
    '<svg class="fx fx-step fx-tap" viewBox="0 0 44 44" aria-hidden="true"><circle class="ring" cx="16" cy="12" r="11" fill="none" stroke="#3B82F6" stroke-width="3" opacity="0"/><path class="tap" fill="#1F2530" stroke="#fff" stroke-width="2.500" stroke-linejoin="round" d="m15 11 20 9-8.500 3-3.500 8.500z"/></svg>',
    '<svg class="fx fx-step fx-draw" viewBox="0 0 104 80" aria-hidden="true"><rect fill="#fff" x="2" y="4" width="92" height="70" rx="12"/><circle class="r" cx="13" cy="14" r="2.500"/><circle class="y" cx="21" cy="14" r="2.500"/><circle class="g" cx="29" cy="14" r="2.500"/><rect class="b wide" x="12" y="24" width="50" height="9" rx="4.500"/><rect class="p wide d1" x="12" y="39" width="38" height="6" rx="3"/><rect class="p pop d2" x="12" y="52" width="20" height="14" rx="4"/><rect class="p pop d3" x="37" y="52" width="20" height="14" rx="4"/><g class="pen"><path class="y" d="m64 56 18-20 8 7-18 20-10 3z"/><path fill="#1F2530" d="m62 66 1-5 4 3.500z"/></g></svg>',
    '<svg class="fx fx-step fx-live" viewBox="0 0 130 46" aria-hidden="true"><rect fill="#fff" x="2" y="4" width="124" height="38" rx="19"/><circle class="g pop" cx="22" cy="23" r="10"/><path class="wl draw" pathLength="1" d="m17.500 23 3.500 3.500 6-7"/><text x="40" y="28.500" font-family="Avenir Next,Nunito Sans,sans-serif" font-size="15" font-weight="700" fill="#177A43">You’re live</text></svg>'
  ];

  function each(sel, fn) { [].forEach.call(document.querySelectorAll(sel), fn); }
  function put(sel, names, where) {
    each(sel, function (el, i) { if (names[i]) el.insertAdjacentHTML(where || 'afterbegin', svg(ART[names[i]])); });
  }

  put('.inc-grid li', ['design', 'phone', 'chat', 'bars', 'search', 'server', 'shield', 'update', 'heart']);
  each('.ccard .ic', function (el, i) { el.innerHTML = svg(ART[['mail', 'chat'][i]]); });
  each('.ecard .ic', function (el, i) { el.innerHTML = svg(ART[['heart', 'search', 'shield'][i]]); });
  put('#plans .plan', ['gift', 'calendar', 'star']);
  put('.p-card', ['coins', 'gift', 'share']);
  var hero = { terms: 'doc', cookies: 'cookie' }[location.pathname.replace(/^\/|\.html$/g, '')];
  var head = hero && document.querySelector('.page-hero');
  if (head) head.insertAdjacentHTML('afterbegin', svg(ART[hero], 'fx-hero'));

  each('#how .step3-img', function (img, i) {
    var box = document.createElement('div');       // the picture itself is cropped, so the drawing sits on a wrapper
    box.className = 'step3-pic';
    img.parentNode.insertBefore(box, img);
    box.appendChild(img);
    box.insertAdjacentHTML('beforeend', STEPS[i] || '');
  });

  if (!('IntersectionObserver' in window)) return;
  var io = new IntersectionObserver(function (es) { es.forEach(function (e) { e.target.classList.toggle('on', e.isIntersecting); }); }, { threshold: 0.2 });
  each('.fx', function (el) { io.observe(el); });
})();
