// Smoke test for the Doom guest's wasmCraft ABI. SPDX-License-Identifier: GPL-2.0-or-later
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');

const [wasmPath, wadPath] = process.argv.slice(2);
if (!wasmPath || !wadPath) {
  console.error('Usage: node smoke.cjs doom.wasm /path/to/doom.wad');
  process.exit(2);
}

const wasm = new WebAssembly.Module(fs.readFileSync(wasmPath));
assert.deepEqual(WebAssembly.Module.imports(wasm).map(({ module, name }) => [module, name]).sort(), [
  ['wc', 'call'], ['wc', 'pull'], ['wc', 'take'],
]);
const wad = fs.readFileSync(wadPath);
const done = Symbol('end of smoke test');
let instance, reply;
let ticks = 0, timer = 0, reads = 0, frames = 0;
const frameHashes = new Set();
const pendingKeys = new Map([[40, 's3:keyn32;F'], [76, 's6:key_upn32;']]);
let problem;

function memory() {
  return new Uint8Array(instance.exports.memory.buffer);
}

function text(at, size) {
  return Buffer.from(memory().subarray(at, at + size)).toString();
}

const wc = {
  call(device, deviceSize, method, methodSize, args, argsSize) {
    const endpoint = text(device, deviceSize) + '.' + text(method, methodSize);
    switch (endpoint) {
      case 'fs.readFile':
        assert.equal(text(args, argsSize), 's9:/doom.wad');
        reads++;
        reply = Buffer.concat([Buffer.from('Os' + wad.length + ':'), wad]);
        break;
      case 'display.present': {
        // n320;n200;s64000:<indices>{s7:palettes768:<rgb>s6:aspectn<4/3>;}
        const prefix = 'n320;n200;s64000:';
        assert.equal(text(args, prefix.length), prefix);
        let at = args + prefix.length;
        const pixels = memory().subarray(at, at + 64000);
        at += 64000;
        const paletteStart = '{s7:palettes768:';
        assert.equal(text(at, paletteStart.length), paletteStart, 'the palette follows the pixels');
        at += paletteStart.length;
        const palette = memory().subarray(at, at + 768);
        at += 768;
        assert.match(text(at, args + argsSize - at), /^s6:aspectn1\.333\d*;}$/);
        assert.ok(new Set(palette).size > 32, 'a real palette, not a blank one');
        frameHashes.add(createHash('sha256').update(pixels).update(palette).digest('hex'));
        frames++;
        reply = Buffer.from('O');
        break;
      }
      case 'os.clock':
        reply = Buffer.from('On' + ticks / 20 + ';');
        break;
      case 'os.startTimer':
        reply = Buffer.from('On' + ++timer + ';');
        break;
      case 'term.write':
        problem = text(args, argsSize);
        reply = Buffer.from('O');
        break;
      default:
        reply = Buffer.from('O');
    }
    return reply.length;
  },
  take(at) {
    memory().set(reply, at);
  },
  pull() {
    const key = pendingKeys.get(ticks);
    if (key) {
      pendingKeys.delete(ticks);
      reply = Buffer.from(key);
    } else {
      if (++ticks >= 120) throw done;
      reply = Buffer.from('s5:timern' + timer + ';');
    }
    return reply.length;
  },
};

instance = new WebAssembly.Instance(wasm, { wc });
try {
  instance.exports.wc_main();
  assert.fail(problem || 'Doom returned before reaching gameplay');
} catch (error) {
  if (error !== done) throw error;
}

assert.equal(reads, 1);
assert.equal(pendingKeys.size, 0);
assert.ok(frames > 100, 'Doom continued presenting its view');
assert.ok(frameHashes.size > 15, 'Doom generated distinct frames');
console.log(`Doom presented ${frames} indexed frames with their palette (${frameHashes.size} distinct).`);
