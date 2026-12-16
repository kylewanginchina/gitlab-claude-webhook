const assert = require('node:assert/strict');
const { version } = require('../package.json');
const tag = 'v' + version;

assert.match(tag, /^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/, 'Expected a stable vX.Y.Z tag');
if (process.argv[2] !== undefined) {
  assert.equal(process.argv[2], tag, 'Tag must match package.json');
}
assert.equal(require('../frontend/package.json').version, version, 'Frontend version mismatch');
for (const file of ['../package-lock.json', '../frontend/package-lock.json']) {
  const lock = require(file);
  assert.equal(lock.version, version, file);
  assert.equal(lock.packages[''].version, version, file);
}
console.log(tag);
