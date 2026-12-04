#!/usr/bin/env python3
"""Esporta casi Detective rivisti e approvati per un lotto Allusive isolato.

Input: JSON di revisione admin con "casi" (o una lista di casi), e un registro
locale {id: {"prima": "allusive"|"proprietario", "dopo": idem}}.
Le note di revisione non diventano dati di addestramento. L'export non fa
richieste di rete, non allena e non pubblica nulla. Il caso e tutte le sue
revisioni rimangono nello stesso split. Il registro va compilato dopo aver
verificato la provenienza effettiva dei testi.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path

FIELDS = ('tema', 'titolo', 'intro', 'sospettati', 'colpevole',
          'movente', 'moventiFalsi', 'capitoli', 'finale')
ALLOWED = {'allusive', 'proprietario'}


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':'))


def content(case):
    return {k: case[k] for k in FIELDS if k in case}


def split_for(case_id):
    return 'test' if int(hashlib.sha256(case_id.encode()).hexdigest()[:16], 16) % 5 == 0 else 'train'


def triples(cases, registry):
    out = {'train': [], 'test': []}
    skipped = Counter()
    seen = set()
    for c in cases:
        cid = str(c.get('id', '')) if isinstance(c, dict) else ''
        if not cid.startswith('caso-') or cid in seen:
            skipped['id_mancante_o_duplicato'] += 1
            continue
        seen.add(cid)
        if c.get('stato') != 'ok' or not (c.get('deciso') or {}).get('quando'):
            skipped['non_approvato'] += 1
            continue
        source = registry.get(cid, {})
        if not isinstance(source, dict) or not all(source.get(k) in ALLOWED for k in ('prima', 'dopo')):
            skipped['provenienza_non_verificata'] += 1
            continue
        proof = c.get('verifica') or {}
        checks = proof.get('prove') or []
        if (proof.get('giusta') is not True or proof.get('giri') != 3 or len(checks) != 3
                or any(not isinstance(x, dict) or x.get('giro') != n
                       or x.get('coerente') is not True
                       or x.get('risposta') != c.get('colpevole')
                       for n, x in enumerate(checks, 1))):
            skipped['tre_verifiche_non_documentate'] += 1
            continue
        hist = c.get('storia') or []
        pair = hist[-1] if hist and isinstance(hist[-1], dict) else {}
        prev = pair.get('prima')
        if not isinstance(prev, dict) or not any(isinstance(m, dict) and m.get('motivo', '').strip()
                                                 for m in (pair.get('motivi') or [])):
            skipped['manca_correzione_motivata'] += 1
            continue
        before, after = content(prev), content(c)
        if not all(x.get('titolo') and x.get('capitoli') for x in (before, after)) or before == after:
            skipped['correzione_non_dimostrata'] += 1
            continue
        fingerprint = hashlib.sha256(canonical(after).encode()).hexdigest()
        if proof.get('sha256') != fingerprint:
            skipped['verifica_non_legata_alla_versione'] += 1
            continue
        out[split_for(cid)].append({
            'id_caso': cid,
            'provenienza': {k: source[k] for k in ('prima', 'dopo')},
            'prima': before,
            'corretto': after,
            'modifiche': [k for k in FIELDS if before.get(k) != after.get(k)],
        })
    return out, dict(skipped)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('export_admin', type=Path)
    parser.add_argument('provenienza', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    data = json.loads(args.export_admin.read_text(encoding='utf-8'))
    reg = json.loads(args.provenienza.read_text(encoding='utf-8'))
    cases = data.get('casi', []) if isinstance(data, dict) else data
    if not isinstance(cases, list) or not isinstance(reg, dict):
        parser.error('formato non riconosciuto')
    records, skipped = triples(cases, reg)
    args.output.mkdir(mode=0o700, parents=True, exist_ok=True)
    for name, rows in records.items():
        dest = args.output / (name + '.jsonl')
        with dest.open('x', encoding='utf-8') as f:
            for row in rows:
                f.write(canonical(row) + '\n')
    print(canonical({**{k: len(v) for k, v in records.items()}, 'esclusi': skipped}))


if __name__ == '__main__':
    main()
