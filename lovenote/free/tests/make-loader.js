// Writes ../loader.js, the text the first person pastes, from the template in core.js.
const fs = require('fs'), path = require('path'), at = (f) => path.join(__dirname, '..', f);
const m = { exports: {} };
new Function('module', 'FileManager', fs.readFileSync(at('core.js'), 'utf8'))(m, { local: () => ({}) });
fs.writeFileSync(at('loader.js'), m.exports.loaderText(''));
