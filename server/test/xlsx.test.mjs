import test from 'node:test';
import assert from 'node:assert/strict';
import { buildXlsx, colName, crc32, unzip, zip } from '../src/xlsx.mjs';

test('crc32 and zip round trip', () => {
  assert.equal(crc32(Buffer.from('123456789')), 0xcbf43926);
  const big = Buffer.from('solar '.repeat(5000));
  const out = unzip(zip([{ name: 'a.txt', data: Buffer.from('hello') }, { name: 'dir/b.txt', data: big }]));
  assert.equal(out['a.txt'].toString(), 'hello');
  assert.equal(out['dir/b.txt'].length, big.length);
});

test('column letters', () => {
  assert.deepEqual([0, 1, 25, 26, 27, 51, 52, 701, 702].map(colName), ['A', 'B', 'Z', 'AA', 'AB', 'AZ', 'BA', 'ZZ', 'AAA']);
});

test('a workbook has the right parts, numbers stay numbers and text is escaped', () => {
  const buf = buildXlsx([
    {
      name: 'People',
      columns: [{ header: 'Name', width: 20 }, { header: 'Salary', type: 'money' }, { header: 'Active' }],
      rows: [['A & B <Ltd>', 25000, true], ['=SUM(A1)', 0, false], ['Plain', null, '']],
    },
    { name: 'Bad:name/with*chars?[x]', columns: [{ header: 'X' }], rows: [] },
    { name: 'People', columns: [{ header: 'X' }], rows: [['é ग्राहक']] },
  ]);
  assert.equal(buf.subarray(0, 2).toString(), 'PK');
  const f = unzip(buf);
  assert.deepEqual(Object.keys(f).sort(), ['[Content_Types].xml', '_rels/.rels', 'xl/_rels/workbook.xml.rels', 'xl/styles.xml', 'xl/workbook.xml', 'xl/worksheets/sheet1.xml', 'xl/worksheets/sheet2.xml', 'xl/worksheets/sheet3.xml']);
  const wb = f['xl/workbook.xml'].toString();
  assert.match(wb, /<sheet name="People" sheetId="1" r:id="rId1"\/>/);
  assert.match(wb, /<sheet name="Bad-name-with-chars--x-" sheetId="2"/);
  assert.match(wb, /<sheet name="People 2" sheetId="3"/, 'a repeated name is made unique');
  const s1 = f['xl/worksheets/sheet1.xml'].toString();
  assert.match(s1, /<t xml:space="preserve">A &amp; B &lt;Ltd&gt;<\/t>/);
  assert.match(s1, /<c r="B2" s="2"><v>25000<\/v><\/c>/);
  assert.match(s1, /<t xml:space="preserve">Yes<\/t>/);
  assert.match(s1, /<t xml:space="preserve">=SUM\(A1\)<\/t>/, 'a formula-looking text stays plain text');
  assert.doesNotMatch(s1, /r="B4"/, 'empty cells are left out');
  assert.match(s1, /<autoFilter ref="A1:C4"\/>/);
  assert.match(f['xl/worksheets/sheet3.xml'].toString(), /é ग्राहक/);
  assert.doesNotMatch(f['xl/worksheets/sheet2.xml'].toString(), /autoFilter/);
});
