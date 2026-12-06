#!/usr/bin/env bash
# Confirms your project can call the model BEFORE you build anything on it.
# Usage: ./scripts/05-check-model.sh [model]      default: gemini-3.8-flash
set -euo pipefail
source "$(dirname "$0")/env.sh"
MODEL=${1:-gemini-3.8-flash}
pip install --quiet --user google-genai
python3 - "$PROJECT_ID" "$MODEL" <<'PY'
import sys
from google import genai
p, m = sys.argv[1:3]
r = genai.Client(vertexai=True, project=p, location="global").models.generate_content(model=m, contents="Reply with the single word: ready")
print(m, "->", r.text.strip())
PY
