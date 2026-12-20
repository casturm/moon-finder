(() => {
  const el = id => document.getElementById(id);
  if (!window.SunCalc) {
    el('daily').hidden = false;
    el('daily').textContent = 'Moon estimates unavailable. You can still browse the stories below.';
    return;
  }

  const phases = [
    ['New moon', 'Try the western sky after sunset over the next few days. How soon can you spot the returning crescent?'],
    ['Waxing crescent', 'Look for a faint glow on the unlit side. Sunlight reflected by Earth can reveal the whole disk.'],
    ['First quarter', 'Scan the boundary between light and dark with binoculars. Long shadows bring crater rims into relief.'],
    ['Waxing gibbous', 'Sketch the narrow strip of darkness along the edge. Compare it with tomorrow’s Moon.'],
    ['Full moon', 'Trace the dark plains with your eyes. What pattern do you see before you look at a lunar map?'],
    ['Waning gibbous', 'Try looking west in the morning. Can you still pick out the dark plains against a blue sky?'],
    ['Last quarter', 'Look for the half-lit Moon in the morning. Along the dividing line, the Sun is setting on the lunar landscape.'],
    ['Waning crescent', 'Check the eastern sky before dawn. Watch how the crescent thins from one morning to the next.']
  ];
  const day = 86400000;
  const key = d => [d.getFullYear(), d.getMonth()+1, d.getDate()]
    .map(n => String(n).padStart(2,'0')).join('-');
  const url = d => '?date=' + key(d);
  const requested = new URLSearchParams(location.search).get('date');
  const selected = new Date(requested + 'T12:00:00');
  const fixed = /^([12]\d)\d\d-\d\d-\d\d$/.test(requested) && key(selected) === requested;
  let coords, rendered;

  // Find the next half-cycle crossing, ignoring the wrap at new moon.
  function untilFull(noon) {
    let before = SunCalc.getMoonIllumination(noon).phase;
    for (let i = 1; i <= 32; i++) {
      const after = SunCalc.getMoonIllumination(new Date(+noon + i*day)).phase;
      if (before < .5 && after >= .5) {
        return Math.round(i - 1 + (.5-before)/(after-before));
      }
      before = after;
    }
  }

  // Sample actual local midnight to midnight, including 23/25-hour days.
  function showTimes(noon) {
    const { latitude, longitude } = coords;
    const start = new Date(noon).setHours(0,0,0,0);
    const end = new Date(noon).setHours(24,0,0,0);
    const height = t => SunCalc.getMoonPosition(new Date(t), latitude, longitude).altitude
      - .133 * Math.PI / 180; // SunCalc moonrise threshold
    const clock = t => new Date(t).toLocaleTimeString([], {hour:'numeric', minute:'2-digit'});
    let a = height(start);
    const events = [];
    const step = 5 * 60000;
    for (let t = start + step; t <= end; t += step) {
      const b = height(t);
      if ((a > 0) !== (b > 0)) {
        const crossing = t - step * b / (b-a);
        if (crossing < end) events.push((b > 0 ? 'Moonrise ' : 'Moonset ') + clock(crossing));
      }
      a = b;
    }
    el('times').textContent = events.join(' · ') ||
      'Moon stays ' + (a > 0 ? 'above' : 'below') + ' the horizon this day.';
  }

  function render() {
    const noon = fixed ? selected : new Date();
    noon.setHours(12,0,0,0);
    rendered = key(noon);
    const offset = n => new Date(noon.getFullYear(), noon.getMonth(), noon.getDate()+n, 12);
    el('prev').href = url(offset(-1));
    el('next').href = url(offset(1));
    el('date').href = url(noon);
    el('date').textContent = noon.toLocaleDateString('en-US', {dateStyle:'full'});
    const {phase, fraction} = SunCalc.getMoonIllumination(noon);
    const index = Math.abs(phase*4 - Math.round(phase*4)) < .065
      ? Math.round(phase*4)*2 % 8 : Math.floor(phase*4)*2 + 1;
    const [label, tip] = phases[index];
    el('phase').textContent = String.fromCodePoint(0x1f311 + index) + ' ' + label;
    el('tip').textContent = tip;
    const days = untilFull(noon);
    el('light').textContent = Math.round(fraction*100) + '% illuminated · ' +
      (days === 0 ? 'Full moon within hours' : 'Next full moon in about ' + days + (days === 1 ? ' day' : ' days'));
    el('zone').textContent = 'Estimates in ' + Intl.DateTimeFormat().resolvedOptions().timeZone +
      ' · Phase at noon · Location stays in this tab.';
    const stories = [...document.querySelectorAll('main ul li')].filter(li =>
      li.querySelector('a') && li.querySelector('small')?.textContent <= rendered);
    const pick = el('pick');
    pick.textContent = 'From the archive · ';
    pick.hidden = !stories.length;
    if (stories.length) {
      const n = Math.abs(Date.parse(rendered)/day) % stories.length;
      pick.append(stories[n].querySelector('a').cloneNode(true));
    }
    if (coords) showTimes(noon);
    el('daily').hidden = false;
  }

  el('locate').onclick = () => {
    const failed = () => { el('times').textContent = 'Location unavailable. Allow location access and try again.'; };
    if (!navigator.geolocation) return failed();
    el('times').textContent = 'Finding your location…';
    navigator.geolocation.getCurrentPosition(position => {
      coords = position.coords;
      render();
    }, failed, {timeout:10000});
  };
  render();
  if (!fixed) {
    const refresh = () => { if (key(new Date()) !== rendered) render(); };
    setInterval(refresh, 60000);
    document.addEventListener('visibilitychange', refresh);
  }
})();
