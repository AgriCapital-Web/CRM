#!/usr/bin/env python3
"""Synchronise le catalogue JSON partagé dans l'Edge Function Deno."""
from pathlib import Path
import json
import re
ROOT = Path(__file__).resolve().parents[1]
FIELDS = ROOT / "supabase" / "functions" / "_shared" / "fields.json"
TARGET = ROOT / "supabase" / "functions" / "generate-contract" / "index.ts"
source = TARGET.read_text(encoding="utf-8")
value = json.loads(FIELDS.read_text(encoding="utf-8"))
literal = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
pattern = r"const FIELDS = /\\*__EMBEDDED_FIELDS__\\*/ .*? as const;"
updated, count = re.subn(pattern, "const FIELDS = /*__EMBEDDED_FIELDS__*/ " + literal + " as const;", source, count=1, flags=re.DOTALL)
if count != 1: raise SystemExit("Marqueur EMBEDDED_FIELDS absent ou dupliqué")
TARGET.write_text(updated, encoding="utf-8")
print(f"Catalogue intégré : {len(literal)} caractères")
