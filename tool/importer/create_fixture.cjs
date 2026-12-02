// Run with Node.js. Uses only the already-vendored alphaTab dependency.
const fs = require('fs');
const path = require('path');
const alphaTab = require('../../assets/importer/alphaTab.min.js');
const score = alphaTab.importer.ScoreLoader.loadAlphaTex('\\title "Import fixture" \\tempo 90 . 0.6 12.1 (0.6 2.5 2.4).4 | 3.2.2 0.1.2');
const bytes = new alphaTab.exporter.Gp7Exporter().export(score, new alphaTab.Settings());
fs.writeFileSync(path.join(__dirname, '../../test/fixtures/exercise.gp'), bytes);
