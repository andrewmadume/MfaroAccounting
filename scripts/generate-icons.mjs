import sharp from 'sharp';
import {readFile} from 'node:fs/promises';
const icon=await readFile('public/icon.svg');
for(const size of [192,512]) await sharp(icon).resize(size,size).png().toFile(`public/icon-${size}.png`);
