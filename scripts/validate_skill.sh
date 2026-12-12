#!/bin/bash
# validate_skill.sh - Validate a skill before publishing
# Usage: bash validate_skill.sh <path/to/skill-folder>

set +e  # Don't exit on non-zero returns (grep returns 1 when no match)

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

PASSED=0
FAILED=0
WARNINGS=0

pass() { echo -e "${GREEN}  PASS${NC} $1"; ((PASSED++)); }
fail() { echo -e "${RED}  FAIL${NC} $1"; ((FAILED++)); }
warn() { echo -e "${YELLOW}  WARN${NC} $1"; ((WARNINGS++)); }

# Validate args
if [ $# -lt 1 ]; then
  echo -e "${RED}Usage: bash validate_skill.sh <path/to/skill-folder>${NC}"
  exit 1
fi

SKILL_DIR="$1"

if [ ! -d "$SKILL_DIR" ]; then
  echo -e "${RED}Error: Directory not found: $SKILL_DIR${NC}"
  exit 1
fi

SKILL_FILE="$SKILL_DIR/SKILL.md"
SKILL_NAME=$(basename "$SKILL_DIR")

echo ""
echo "Validating skill: $SKILL_NAME"
echo "Path: $SKILL_DIR"
echo ""

# ─────────────────────────────────────
# CHECK 1: SKILL.md exists
# ─────────────────────────────────────
echo "1. Core File Check"
if [ -f "$SKILL_FILE" ]; then
  pass "SKILL.md exists"
else
  fail "SKILL.md not found"
  echo -e "${RED}Cannot continue without SKILL.md${NC}"
  exit 1
fi

# ─────────────────────────────────────
# CHECK 2: YAML Frontmatter
# ─────────────────────────────────────
echo "2. YAML Frontmatter"

# Check frontmatter markers
FRONTMATTER_START=$(head -1 "$SKILL_FILE")
if [ "$FRONTMATTER_START" = "---" ]; then
  pass "Frontmatter opening marker"
else
  fail "Missing frontmatter opening '---' on line 1"
fi

# Check closing marker
CLOSING_LINE=$(awk 'NR>1 && /^---$/{print NR; exit}' "$SKILL_FILE")
if [ -n "$CLOSING_LINE" ]; then
  pass "Frontmatter closing marker (line $CLOSING_LINE)"
else
  fail "Missing frontmatter closing '---'"
fi

# Check name field
if grep -q "^name:" "$SKILL_FILE"; then
  NAME_VALUE=$(grep "^name:" "$SKILL_FILE" | head -1 | sed 's/^name: *//')
  if echo "$NAME_VALUE" | grep -qE '^[a-z0-9]+(-[a-z0-9]+)*$'; then
    pass "name field: $NAME_VALUE"
  else
    fail "name must be lowercase letters/digits/hyphens; no leading, trailing, or consecutive hyphens: $NAME_VALUE"
  fi
else
  fail "Missing 'name:' field in frontmatter"
fi

# Check description field
if grep -q "^description:" "$SKILL_FILE"; then
  DESC_VALUE=$(grep "^description:" "$SKILL_FILE" | head -1 | sed 's/^description: *//')
  DESC_LEN=${#DESC_VALUE}
  if [ $DESC_LEN -le 50 ]; then
    fail "description too short ($DESC_LEN chars) - needs to be comprehensive"
  elif [ $DESC_LEN -le 1024 ]; then
    pass "description field ($DESC_LEN chars)"
  else
    fail "description too long ($DESC_LEN chars) - max 1024 per Agent Skills spec"
  fi

  # Check for NOT clause
  if echo "$DESC_VALUE" | grep -qi "NOT for\|NOT applicable\|not for"; then
    pass "description includes NOT clause"
  else
    warn "description missing NOT clause (recommended for preventing false triggers)"
  fi
else
  fail "Missing 'description:' field in frontmatter"
fi

# Check for non-standard top-level fields.
# Valid top-level per Agent Skills spec (agentskills.io): name, description (required);
# license, compatibility, metadata, allowed-tools (optional). version/author belong under metadata:.
NON_STANDARD_FIELDS=("version:" "author:" "language_pairs:")
for field in "${NON_STANDARD_FIELDS[@]}"; do
  if awk "NR>1 && NR<$CLOSING_LINE" "$SKILL_FILE" 2>/dev/null | grep -q "^$field"; then
    warn "Non-standard top-level field: $field (put under metadata: per Agent Skills spec)"
  fi
done

# ─────────────────────────────────────
# CHECK 3: Line Count
# ─────────────────────────────────────
echo "3. Size Check"
LINE_COUNT=$(wc -l < "$SKILL_FILE" | tr -d ' ')
if [ "$LINE_COUNT" -le 500 ]; then
  pass "SKILL.md is $LINE_COUNT lines (recommended ≤500)"
else
  warn "SKILL.md is $LINE_COUNT lines (over the 500-line guideline — 500 is a recommendation, not a hard limit; line count ≠ token count. High-frequency inline lookup tables are fine to keep; otherwise sink detail to references/)"
fi

# ─────────────────────────────────────
# CHECK 4: TODO Check
# ─────────────────────────────────────
echo "4. TODO Placeholders"
TODO_COUNT=$(grep -ci "TODO" "$SKILL_FILE" 2>/dev/null)
if [ -z "$TODO_COUNT" ]; then TODO_COUNT=0; fi
if [ "$TODO_COUNT" -eq 0 ]; then
  pass "No TODO placeholders remaining"
else
  fail "$TODO_COUNT TODO placeholders found - replace before publishing"
fi

# ─────────────────────────────────────
# CHECK 5: Forbidden Files
# ─────────────────────────────────────
echo "5. Forbidden Files"
# Auxiliary files. Official Agent Skills spec has NO "forbidden files" rule.
# LICENSE is required by skills.sh; README/CHANGELOG are legitimate repo-level files
# when the skill directory doubles as a git repo. Warn only, never fail.
AUX_FILES=("README.md" "INSTALLATION.md" "CHANGELOG.md" "QUICK_REFERENCE.md" "TESTING.md" "LICENSE.md" "COMPREHENSIVE_TEST_SUITE.md")
FOUND_AUX=0
for file in "${AUX_FILES[@]}"; do
  if [ -f "$SKILL_DIR/$file" ]; then
    case "$file" in
      README.md|CHANGELOG.md|LICENSE.md)
        warn "$file present — legitimate if this directory doubles as a git repo (LICENSE is required by skills.sh); a pure skill dir can keep these at repo root" ;;
      *)
        warn "$file present — usually unnecessary for an AI agent; consider removing" ;;
    esac
    ((FOUND_AUX++))
  fi
done
if [ $FOUND_AUX -eq 0 ]; then
  pass "No auxiliary files"
fi

# ─────────────────────────────────────
# CHECK 6: Phantom References
# ─────────────────────────────────────
echo "6. Reference Integrity"
PHANTOM=0
# Check for referenced files in SKILL.md
while IFS= read -r ref; do
  REF_PATH="$SKILL_DIR/$ref"
  if [ ! -f "$REF_PATH" ] && [ ! -d "$REF_PATH" ]; then
    fail "Phantom reference: $ref (referenced in SKILL.md but doesn't exist)"
    ((PHANTOM++))
  fi
done < <(grep -oE '(scripts|references|assets)/[a-zA-Z0-9._-]+\.[a-zA-Z0-9]+' "$SKILL_FILE" 2>/dev/null | sort -u)

if [ $PHANTOM -eq 0 ]; then
  pass "All referenced files exist"
fi

# ─────────────────────────────────────
# CHECK 7: Script Executability
# ─────────────────────────────────────
echo "7. Script Check"
if [ -d "$SKILL_DIR/scripts" ]; then
  SCRIPT_COUNT=$(find "$SKILL_DIR/scripts" -type f \( -name "*.sh" -o -name "*.py" -o -name "*.cjs" \) | wc -l | tr -d ' ')
  if [ "$SCRIPT_COUNT" -gt 0 ]; then
    while IFS= read -r script; do
      if [ -x "$script" ]; then
        pass "$(basename "$script") is executable"
      else
        warn "$(basename "$script") is not executable (run: chmod +x)"
      fi
    done < <(find "$SKILL_DIR/scripts" -type f \( -name "*.sh" -o -name "*.py" -o -name "*.cjs" \))
  else
    pass "No scripts to check (scripts/ empty or no recognized extensions)"
  fi
else
  pass "No scripts/ directory (optional)"
fi

# ─────────────────────────────────────
# CHECK 8: Skill Name Matches Folder
# ─────────────────────────────────────
echo "8. Naming Consistency"
if [ -n "$NAME_VALUE" ]; then
  if [ "$NAME_VALUE" = "$SKILL_NAME" ]; then
    pass "Skill name matches folder name: $SKILL_NAME"
  else
    # Resolve a symlink mount: when validated against the physical directory but
    # mounted via ~/.dsh/skills/<name> or ~/.claude/skills/<name>, the loaded name
    # is the symlink name, not the physical dir name.
    RESOLVED_LINK=""
    for base in "$HOME/.dsh/skills" "$HOME/.claude/skills"; do
      if [ -e "$base/$NAME_VALUE" ]; then
        LINK_TARGET=$(cd "$base/$NAME_VALUE" 2>/dev/null && pwd -P)
        SKILL_PHYS=$(cd "$SKILL_DIR" 2>/dev/null && pwd -P)
        if [ -n "$LINK_TARGET" ] && [ "$LINK_TARGET" = "$SKILL_PHYS" ]; then
          RESOLVED_LINK="$base/$NAME_VALUE"
        fi
      fi
    done
    if [ -n "$RESOLVED_LINK" ]; then
      pass "Skill name ($NAME_VALUE) matches symlink mount $RESOLVED_LINK (physical dir: $SKILL_NAME)"
    else
      warn "Skill name ($NAME_VALUE) doesn't match folder name ($SKILL_NAME). If mounted via symlink under a different name, this is expected."
    fi
  fi
fi

# ─────────────────────────────────────
# SUMMARY
# ─────────────────────────────────────
echo ""
echo "═══════════════════════════════════════════"
echo "VALIDATION SUMMARY: $SKILL_NAME"
echo "═══════════════════════════════════════════"
TOTAL=$((PASSED + FAILED))
echo -e "${GREEN}  PASSED:   $PASSED${NC}"
echo -e "${RED}  FAILED:   $FAILED${NC}"
echo -e "${YELLOW}  WARNINGS: $WARNINGS${NC}"
echo ""

if [ $FAILED -eq 0 ]; then
  echo -e "${GREEN}RESULT: READY TO PUBLISH${NC}"
  echo ""
  echo "Next steps:"
  echo "  1. Push to GitHub"
  echo "  2. Verify at: https://skills.sh/<username>/<repo>/$SKILL_NAME"
  echo "  3. Users install: npx skills add https://github.com/<username>/<repo> --skill $SKILL_NAME"
  exit 0
else
  echo -e "${RED}RESULT: FIX $FAILED ERROR(S) BEFORE PUBLISHING${NC}"
  exit 1
fi
