import { test } from 'node:test';
import assert from 'node:assert/strict';
import { decodeHtmlEntities } from '../src/validation.js';

// Characters built from code points, like clean-text.test.js
const E_ACUTE = String.fromCodePoint(0xe9);
const SMILE = String.fromCodePoint(0x1f600);

test('decodeHtmlEntities decodes the named entities', () => {
  assert.equal(decodeHtmlEntities('Rock &amp; Roll'), 'Rock & Roll');
  assert.equal(
    decodeHtmlEntities('&lt;b&gt; &quot;Live&quot; &apos;84 &#39;85'),
    `<b> "Live" '84 '85`,
  );
});

test('decodeHtmlEntities decodes decimal and hexadecimal forms', () => {
  assert.equal(
    decodeHtmlEntities('Caf&#233; &#38; Caf&#xE9; &#X26;'),
    `Caf${E_ACUTE} & Caf${E_ACUTE} &`,
  );
  assert.equal(decodeHtmlEntities('&#128512; &#x1f600;'), `${SMILE} ${SMILE}`);
});

test('decodeHtmlEntities decodes once: an escaped entity stays an entity', () => {
  assert.equal(decodeHtmlEntities('&amp;lt;3 &amp;#38; &amp;amp;'), '&lt;3 &#38; &amp;');
});

test('decodeHtmlEntities leaves unknown entities as written', () => {
  for (const text of ['&nbsp;', '&copy; 2024', '&AMP;', '&constructor;', 'Tom &amp Jerry']) {
    assert.equal(decodeHtmlEntities(text), text);
  }
});

test('decodeHtmlEntities leaves invalid and invisible code points as written', () => {
  for (const text of [
    '&#0;',
    '&#xD800;',
    '&#x110000;',
    '&#99999999999999999999;',
    '&#x202E;evil',
    'line&#10;break',
  ]) {
    assert.equal(decodeHtmlEntities(text), text);
  }
});

test('decodeHtmlEntities keeps plain text unchanged', () => {
  for (const text of ['Night Drive', 'AC/DC & Friends', 'a;b&c', '']) {
    assert.equal(decodeHtmlEntities(text), text);
  }
  assert.equal(decodeHtmlEntities(undefined), '');
});
