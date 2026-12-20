import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';

process.env.TZ = 'America/Los_Angeles';
const sun = readFileSync(process.env.SUNCALC_FIXTURE || '/tmp/moon-test-suncalc.js','utf8');
const script = readFileSync('journal/daily.js','utf8');
function view(date, allow=true) {
  const nodes = {};
  const box = {
    URLSearchParams, location:{search:'?date='+date},
    document:{
      getElementById(id) { return nodes[id] ||= {append(a){this.link=a;}}; },
      querySelectorAll() {
        return ['2026-01-01','2027-01-01'].map(d => ({
          querySelector: () => ({textContent:d, cloneNode:()=>d})
        }));
      }
    },
    navigator:{geolocation:{getCurrentPosition(ok,fail) {
      if (allow) ok({coords:{latitude:45.52, longitude:-122.68}});
      else fail();
    }}}
  };
  box.window = box;
  vm.runInNewContext(sun,box);
  vm.runInNewContext(script,box);
  assert.equal(nodes.times,undefined);
  nodes.locate.onclick();
  return nodes;
}
const portland = view('2026-12-19');
assert.match(portland.phase.textContent,/Waxing gibbous/);
assert.match(portland.light.textContent,/about [45] days/);
assert.match(portland.times.textContent,/Moonrise/);
assert.match(portland.times.textContent,/Moonset/);
assert.equal(portland.pick.link,'2026-01-01');
assert.equal(view('2026-12-31').next.href,'?date=2027-01-01');
assert.equal(view('2024-03-01').prev.href,'?date=2024-02-29');
assert.match(view('2026-03-08',false).times.textContent,/unavailable/);
assert.match(view('2026-11-01').times.textContent,/Moonrise/);
