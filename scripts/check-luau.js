// Syntax-checks every .luau file under src/ using luau-parser.
// Run with: npm install && npm run check
const fs = require("fs");
const path = require("path");
const { parse } = require("luau-parser");

const root = path.join(__dirname, "..", "src");
const files = [];

function walk(dir) {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			walk(full);
		} else if (entry.name.endsWith(".luau")) {
			files.push(full);
		}
	}
}
walk(root);
files.sort();

let failed = 0;
for (const file of files) {
	const source = fs.readFileSync(file, "utf8");
	try {
		parse(source, { mode: "nonstrict" });
		console.log("OK   " + path.relative(root, file));
	} catch (err) {
		failed++;
		const msg = String(err && err.message ? err.message : err);
		console.log("FAIL " + path.relative(root, file) + "\n     " + msg.split("\n").join("\n     "));
	}
}
console.log("\n" + (failed === 0 ? "All files parsed cleanly." : failed + " file(s) failed."));
process.exit(failed === 0 ? 0 : 1);
