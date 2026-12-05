// Sinh lib/ui/icon_paths.dart từ bộ biểu tượng ICON của web.
// node tool/gen_icons.js <đường dẫn public/app.js>
const fs = require('fs');
const s = fs.readFileSync(process.argv[2], 'utf8');
const i = s.indexOf('const ICON = {'); let d = 0, j = i + 13;
for (; j < s.length; j++) { if (s[j] === '{') d++; if (s[j] === '}') { d--; if (!d) break; } }
const ICON = eval('(' + s.slice(i + 13, j + 1) + ')');
const esc = (x) => x.replace(/\\/g, '\\\\').replace(/'/g, "\\'").replace(/\$/g, '\\$');
let out = '// Bộ biểu tượng của web (app.js ICON), sinh bằng tool/gen_icons.js. Nét 1.8, đầu tròn, như .icon trong style.css.\n// ignore_for_file: lines_longer_than_80_chars\nconst neoIconPaths = <String, String>{\n';
for (const [k, v] of Object.entries(ICON)) out += `  '${k}': '${esc(v)}',\n`;
fs.writeFileSync(__dirname + '/../lib/ui/icon_paths.dart', out + '};\n');
