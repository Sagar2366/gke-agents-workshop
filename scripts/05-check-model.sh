#!/usr/bin/env bash
# Confirms your project can call the model BEFORE you build anything on it.
# Usage: ./scripts/05-check-model.sh [model]      default: gemini-3.8-flash
set -euo pipefail
cd "$(dirname "$0")/.."   # run from anywhere: work from the repo root
source scripts/env.sh
MODEL=${1:-gemini-3.8-flash}
python3 -m pip install --quiet google-genai bcrypt   # bcrypt is used in step 8 for the Kargo password
python3 - "$PROJECT_ID" "$MODEL" <<'PY'
import sys
from google import genai
p, m = sys.argv[1:3]
c = genai.Client(vertexai=True, project=p, location="global"); r = c.models.generate_content(model=m, contents="Reply with the single word: ready")
print(m, "->", r.text.strip())
PY
