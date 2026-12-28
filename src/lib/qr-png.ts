import { crc32, deflateSync } from "node:zlib";
import { encode } from "uqr";

function chunk(type: string, data: Buffer): Buffer {
  const body = Buffer.concat([Buffer.from(type, "latin1"), data]);
  const out = Buffer.alloc(body.length + 8);
  out.writeUInt32BE(data.length, 0);
  body.copy(out, 4);
  out.writeUInt32BE(crc32(body), body.length + 4);
  return out;
}

/** QR code em PNG preto e branco. Os programas de e-mail não mostram SVG. */
export function qrPng(text: string, scale = 8): Buffer {
  const { data, size } = encode(text, { border: 4 });
  const width = size * scale;
  const rowBytes = Math.ceil(width / 8);
  const raw = Buffer.alloc((rowBytes + 1) * width, 0xff);
  for (let y = 0; y < width; y++) {
    const start = y * (rowBytes + 1);
    raw[start] = 0; // sem filtro
    const line = data[Math.floor(y / scale)];
    for (let x = 0; x < width; x++) if (line[Math.floor(x / scale)]) raw[start + 1 + (x >> 3)] &= ~(0x80 >> (x & 7));
  }
  const head = Buffer.alloc(13);
  head.writeUInt32BE(width, 0);
  head.writeUInt32BE(width, 4);
  head[8] = 1; // um bit por ponto, em tons de cinza
  return Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), chunk("IHDR", head), chunk("IDAT", deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]);
}
