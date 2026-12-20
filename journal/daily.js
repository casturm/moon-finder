(() => {
  const el = id => document.getElementById(id);
  if (!window.SunCalc) {
    el('daily').hidden = false;
    el('daily').textContent = 'Moon estimates unavailable. You can still browse the stories below.';
    return;
  }

  const phases = [
    ['New moon', 'Around new moon, the Moon is usually lost in the Sun’s glare. Over the next few evenings, a thin crescent returns low in the west after sunset.'],
    ['Waxing crescent', 'Sometimes the whole Moon is visible inside the curve of the bright crescent. That faint glow is earthshine, sunlight reflected from Earth onto the Moon.'],
    ['First quarter', 'The Moon looks half lit. Through binoculars, the dividing line looks ragged in places where crater rims catch the first light of lunar sunrise.'],
    ['Waxing gibbous', 'One edge of the Moon still falls short of a perfect circle. The dark sliver shrinks as the Moon fills out. Along that boundary, binoculars can reveal long shadows cast by crater rims.'],
    ['Full moon', 'The dark patches you can see with the naked eye are vast plains of cooled lava. Early astronomers mistook them for seas.'],
    ['Waning gibbous', 'The Moon often lingers in the morning sky after sunrise. Against the blue, its dark plains can look almost as pale as the sky itself.'],
    ['Last quarter', 'The half-lit Moon is often visible in the morning. Along the line between light and dark, the Sun is setting on the Moon.'],
    ['Waning crescent', 'A slender crescent low in the east before sunrise can make a beautiful photograph with a rooftop or a tree in silhouette.']
  ];
  const heading = document.createElement('h3');
  heading.textContent = 'What to look for';
  el('tip').before(heading);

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
