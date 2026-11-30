#!/usr/bin/env bash
# Release do BudDock (ADR 0007, mesma regra). Roda no Mac do Lucas, só quando ele pedir: o CI não tem o certificado.
#   release.sh prepare   -> na branch do PR feat/fix: sobe MARKETING_VERSION, CURRENT_PROJECT_VERSION e CHANGELOG.md
#   release.sh publish   -> na main, depois do merge: build assinado, zip, tag vX.Y.Z e GitHub Release
set -euo pipefail
cd "$(dirname "$0")/.."
team=69D4S5TF8S
marketing() { sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml; }

case "${1:-}" in
prepare)
  # Último passo antes do merge, depois de rebasear na main (ADR 0007): o PR leva a própria versão.
  next=$(scripts/next-version.sh)
  [ "$next" != "$(marketing)" ] || { echo "Nada pede bump nos commits do PR."; exit 1; }
  section=$(scripts/next-version.sh --changelog) # antes do sed: o rascunho parte da versão ainda não subida
  build=$(sed -n 's/^ *CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' project.yml)
  sed -i '' -E "s/^( *MARKETING_VERSION: )\".*\"/\1\"$next\"/; s/^( *CURRENT_PROJECT_VERSION: )\".*\"/\1\"$((build + 1))\"/" project.yml
  # A seção nova entra antes da primeira versão existente, depois do cabeçalho e da nota de formato.
  SECTION="$section" python3 - <<'PY'
import os, re
text = open("CHANGELOG.md").read()
match = re.search(r"^## ", text, re.M)
at = match.start() if match else len(text)
open("CHANGELOG.md", "w").write(text[:at] + os.environ["SECTION"] + "\n\n" + text[at:])
PY
  echo "Preparado $next. Reescreva o rascunho do CHANGELOG.md com o porquê de cada item antes de commitar."
  ;;
publish)
  version=$(marketing); tag="v$version"
  [ "$(git branch --show-current)" = main ] && [ -z "$(git status --porcelain)" ] || { echo "Precisa estar na main limpa."; exit 1; }
  git fetch -q --tags
  ! git rev-parse -q --verify "refs/tags/$tag" >/dev/null || { echo "Tag $tag já existe."; exit 1; }
  derived=$(mktemp -d)
  trap 'rm -rf "$derived"' EXIT
  xcodegen generate >/dev/null
  xcodebuild -scheme BudDock -configuration Release -derivedDataPath "$derived" \
    DEVELOPMENT_TEAM=$team "CODE_SIGN_IDENTITY=Apple Development" -allowProvisioningUpdates build >/dev/null
  app="$derived/Build/Products/Release/BudDock.app"
  signature=$(codesign -dv "$app" 2>&1) # sem pipe para o grep: `grep -q` fecha o pipe e o pipefail vê SIGPIPE
  grep -q "TeamIdentifier=$team" <<<"$signature" || { echo "App sem o time $team."; exit 1; }
  built=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist")
  [ "$built" = "$version" ] || { echo "App $built diverge do project.yml $version."; exit 1; }
  zip="BudDock-$version.zip"
  ditto -c -k --keepParent "$app" "$derived/$zip"
  notes=$(awk -v v="## $version " 'index($0, v) == 1 {on=1; next} /^## / {on=0} on' CHANGELOG.md)
  git tag "$tag" && git push -q origin "$tag"
  gh release create "$tag" "$derived/$zip" --title "BudDock $version" --notes "$notes"
  echo "Publicado $tag. Falta: conferir o release-check da tag e reinstalar em ~/Applications."
  ;;
*) echo "Uso: release.sh prepare|publish"; exit 2 ;;
esac
