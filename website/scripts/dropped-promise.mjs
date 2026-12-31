// Oxlint must see the mistake below. When `npm run lint` calls the comment unused, jsconfig.json leaves the scripts
// out or does not load the types of Node, and a dropped promise passes in every script. Fix jsconfig.json.
import { readFile } from 'node:fs/promises';

export const dropped = () => {
  // oxlint-disable-next-line typescript/no-floating-promises
  readFile('x');
};
