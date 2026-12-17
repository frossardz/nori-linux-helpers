#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
  cat <<'EOF'
nori-sha256-installer.sh

[EN] Installs or uninstalls the nori-sha256 helper.
     Computes SHA-256 checksums with live progress (via pv when available, or
     native sha256sum fallback), verifies source metadata stability before and
     after hashing, and generates portable .sha256 sidecar files.

[PT] Instala ou desinstala o helper nori-sha256.
     Calcula checksums SHA-256 com progresso em tempo real (via pv quando
     disponível, ou fallback nativo com sha256sum), valida estabilidade de
     metadados antes/depois da leitura e gera sidecars .sha256 portáteis.

Usage / Uso:
  bash nori-sha256-installer.sh
  sudo bash nori-sha256-installer.sh --global
  bash nori-sha256-installer.sh --uninstall

Modes / Modos:
  (no args / sem argumento)  Installs to ~/.local/bin for the current user
                             Instala em ~/.local/bin para o usuário atual
  --global                   Installs to /usr/local/bin
                             Instala em /usr/local/bin
  --uninstall                Removes nori-sha256 and cleans PATH entry
                             Remove o nori-sha256 e limpa a entrada no PATH

Note / Observação:
  If run with sudo without --global, it still installs globally to avoid
  accidentally writing to /root/.local/bin.
  Se rodar este instalador com sudo sem --global, ele ainda instala globalmente
  para evitar cair em /root/.local/bin por acidente.
EOF
}

uninstall_nori() {
  local removed=0
  local has_other_nori=0

  echo "==> Desinstalando / Uninstalling nori-sha256..."

  if [ -e "$HOME/.local/bin/nori-sha256" ]; then
    rm -f "$HOME/.local/bin/nori-sha256"
    echo "[OK] Removido / Removed: $HOME/.local/bin/nori-sha256"
    removed=1
  fi

  if [ -e "/usr/local/bin/nori-sha256" ]; then
    if [ "$(id -u)" -eq 0 ]; then
      rm -f "/usr/local/bin/nori-sha256"
    else
      sudo rm -f "/usr/local/bin/nori-sha256"
    fi
    echo "[OK] Removido / Removed: /usr/local/bin/nori-sha256"
    removed=1
  fi

  if [ -d "$HOME/.local/bin" ] && compgen -G "$HOME/.local/bin/nori-*" >/dev/null 2>&1; then
    has_other_nori=1
  fi

  for rc_file in "$HOME/.bashrc" "$HOME/.zshrc"; do
    if [ -f "$rc_file" ] && grep -Fq "# Added by nori-sha256 installer" "$rc_file"; then
      sed -i '/^# Added by nori-sha256 installer$/d' "$rc_file"
      if [ "$has_other_nori" -eq 0 ] && ! grep -Fq "# Added by nori-" "$rc_file"; then
        sed -i '/^export PATH="\$HOME\/\.local\/bin:\$PATH"$/d' "$rc_file"
      fi
      echo "[OK] Entrada de PATH limpa em / PATH entry cleaned in: $rc_file"
      removed=1
    fi
  done

  if [ "$removed" -eq 0 ]; then
    echo "[INFO] Nenhuma instalação ativa encontrada / No active installation found."
  else
    echo
    echo "[OK] nori-sha256 desinstalado com sucesso / uninstalled successfully."
    echo "[INFO] Rode 'hash -r' se quiser limpar o cache da sessão atual / Run 'hash -r' to clear current shell cache."
  fi
}

MODE="${1:-}"

if [ "$#" -gt 1 ]; then
  echo "ERRO: use apenas um argumento / use only one argument." >&2
  usage
  exit 1
fi

case "$MODE" in
  -h|--help)
    usage
    exit 0
    ;;
  --uninstall)
    uninstall_nori
    exit 0
    ;;
  ""|--global)
    ;;
  *)
    echo "ERRO: argumento inválido / invalid argument: $MODE" >&2
    usage
    exit 1
    ;;
esac

if [ "$(id -u)" -eq 0 ]; then
  TARGET_DIR="/usr/local/bin"
else
  TARGET_DIR="$HOME/.local/bin"
fi

if [ "$MODE" = "--global" ]; then
  TARGET_DIR="/usr/local/bin"
fi

TARGET="$TARGET_DIR/nori-sha256"

echo "==> Instalando / Installing nori-sha256 em:"
echo "  $TARGET"

install -d -m 0755 "$TARGET_DIR"

cat > "$TARGET" <<'NORI_SHA256_EOF'
#!/usr/bin/env bash
set -Eeuo pipefail

VERSION="0.1.0"

usage() {
  cat <<'USAGE'
nori-sha256

[EN] Computes the SHA-256 checksum of any file with live progress (via pv
     when installed, or native sha256sum fallback), verifies file metadata
     stability during read, and optionally writes a portable .sha256 sidecar.
     With no arguments, launches an interactive directory/extension/file picker.

[PT] Calcula SHA-256 de qualquer arquivo com progresso (via pv quando instalado,
     ou fallback nativo com sha256sum), valida estabilidade dos metadados
     durante a leitura e gera sidecar .sha256 portátil sob confirmação.
     Sem argumentos, abre um fluxo interativo por diretório, extensão e arquivo.

Usage / Uso:
  nori-sha256
  nori-sha256 /path/to/file.img
  nori-sha256 --help
  nori-sha256 --version
  nori-sha256 --uninstall

Principles / Princípios:
  - Read-only on source file / O arquivo fonte é somente lido;
  - No sidecar created without explicit confirmation / Nenhum sidecar é criado sem confirmação;
  - Metadata (size:mtime:inode) compared before/after / Metadados comparados antes/depois;
  - Portable sidecar using basename / Sidecar portátil gravado com basename.

Examples / Exemplos:
  nori-sha256
  nori-sha256 ~/Downloads/ubuntu-24.04.iso
  nori-sha256 --uninstall
USAGE
}

die() {
  printf 'ERRO: %s\n' "$*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "dependência ausente: $1"
}

human_bytes() {
  local bytes="$1"

  if command -v numfmt >/dev/null 2>&1; then
    numfmt --to=iec-i --suffix=B "$bytes"
  else
    printf '%s bytes\n' "$bytes"
  fi
}

fmt_seconds() {
  local total="$1"
  local h=$(( total / 3600 ))
  local m=$(( (total % 3600) / 60 ))
  local s=$(( total % 60 ))

  if (( h > 0 )); then
    printf '%02dh%02dm%02ds' "$h" "$m" "$s"
  elif (( m > 0 )); then
    printf '%02dm%02ds' "$m" "$s"
  else
    printf '%02ds' "$s"
  fi
}

banner() {
  cat <<'BANNER'
========================================
 Nori SHA-256
========================================
BANNER
}

uninstall_self() {
  local removed=0
  local has_other_nori=0

  echo "==> Desinstalando / Uninstalling nori-sha256..."

  if [ -e "$HOME/.local/bin/nori-sha256" ]; then
    rm -f "$HOME/.local/bin/nori-sha256"
    echo "[OK] Removido / Removed: $HOME/.local/bin/nori-sha256"
    removed=1
  fi

  if [ -e "/usr/local/bin/nori-sha256" ]; then
    if [ "$(id -u)" -eq 0 ]; then
      rm -f "/usr/local/bin/nori-sha256"
    else
      sudo rm -f "/usr/local/bin/nori-sha256"
    fi
    echo "[OK] Removido / Removed: /usr/local/bin/nori-sha256"
    removed=1
  fi

  if [ -d "$HOME/.local/bin" ] && compgen -G "$HOME/.local/bin/nori-*" >/dev/null 2>&1; then
    has_other_nori=1
  fi

  for rc_file in "$HOME/.bashrc" "$HOME/.zshrc"; do
    if [ -f "$rc_file" ] && grep -Fq "# Added by nori-sha256 installer" "$rc_file"; then
      sed -i '/^# Added by nori-sha256 installer$/d' "$rc_file"
      if [ "$has_other_nori" -eq 0 ] && ! grep -Fq "# Added by nori-" "$rc_file"; then
        sed -i '/^export PATH="\$HOME\/\.local\/bin:\$PATH"$/d' "$rc_file"
      fi
      echo "[OK] Entrada de PATH limpa em / PATH entry cleaned in: $rc_file"
      removed=1
    fi
  done

  if [ "$removed" -eq 0 ]; then
    echo "[INFO] Nenhuma instalação ativa encontrada / No active installation found."
  else
    echo
    echo "[OK] nori-sha256 desinstalado com sucesso / uninstalled successfully."
    echo "[INFO] Rode 'hash -r' se quiser limpar o cache da sessão atual / Run 'hash -r' to clear current shell cache."
  fi
}

select_file_interactive() {
  local dir_input ext ext_lc path base base_lc suffix
  local -a all_files=()
  local -a files=()

  printf '\nDiretório [%s]: ' "$PWD"
  IFS= read -r dir_input
  dir_input="${dir_input:-$PWD}"
  dir_input="${dir_input/#\~/$HOME}"

  [ -d "$dir_input" ] || die "diretório não existe: $dir_input"

  printf 'Extensão [ENTER = todos | ex.: img, iso, zip, eml, tar.gz]: '
  IFS= read -r ext

  ext="${ext#.}"
  ext_lc="${ext,,}"

  while IFS= read -r -d '' path; do
    all_files+=("$path")
  done < <(
    find "$dir_input" \
      -maxdepth 1 \
      -type f \
      -print0 \
    | sort -z
  )

  if [ -n "$ext_lc" ]; then
    suffix=".$ext_lc"

    for path in "${all_files[@]}"; do
      base="$(basename "$path")"
      base_lc="${base,,}"

      [[ "$base_lc" == *"$suffix" ]] &&
        files+=("$path")
    done
  else
    files=("${all_files[@]}")
  fi

  ((${#files[@]} > 0)) ||
    die "nenhum arquivo encontrado com esse filtro."

  printf '\nArquivos encontrados:\n\n'

  local i size hsize

  for i in "${!files[@]}"; do
    size="$(stat -c '%s' -- "${files[$i]}")"
    hsize="$(human_bytes "$size")"

    printf ' [%2d] %-12s %s\n' \
      "$((i + 1))" \
      "$hsize" \
      "$(basename "${files[$i]}")"
  done

  local choice choice_num

  while :; do
    printf '\nSelecione o arquivo [1-%d]: ' "${#files[@]}"
    IFS= read -r choice

    if [[ "$choice" =~ ^[0-9]+$ ]]; then
      choice_num=$((10#$choice))

      if (( choice_num >= 1 &&
            choice_num <= ${#files[@]} )); then

        SELECTED_FILE="${files[$((choice_num - 1))]}"
        return 0
      fi
    fi

    printf 'Seleção inválida.\n' >&2
  done
}

hash_file() {
  local file="$1"

  [ -f "$file" ] ||
    die "arquivo não encontrado ou não é arquivo regular: $file"

  [ -r "$file" ] ||
    die "arquivo sem permissão de leitura: $file"

  local size hsize canonical
  local before after
  local start end elapsed
  local hash avg_bps avg_human

  size="$(stat -c '%s' -- "$file")"
  hsize="$(human_bytes "$size")"

  canonical="$(
    realpath -- "$file" 2>/dev/null ||
      printf '%s' "$file"
  )"

  before="$(stat -c '%s:%Y:%i' -- "$file")"

  printf '\nArquivo selecionado:\n'
  printf '  path:    %s\n' "$canonical"
  printf '  tamanho: %s (%s bytes)\n' "$hsize" "$size"
  printf '  mtime:   %s\n' "$(stat -c '%y' -- "$file")"

  printf '\nIniciar SHA-256? [S/n] '

  local answer
  IFS= read -r answer

  case "${answer,,}" in
    ""|s|sim|y|yes)
      ;;
    *)
      printf 'Cancelado.\n'
      exit 0
      ;;
  esac

  printf '\n[NORI] Hashing: %s\n\n' "$(basename "$file")"

  start="$(date +%s)"

  if command -v pv >/dev/null 2>&1; then
    hash="$(
      pv -ptebar -- "$file" |
        sha256sum |
        awk '{print $1}'
    )"
  else
    printf '[NORI][INFO] pv não encontrado; calculando via sha256sum nativo...\n'
    hash="$(
      sha256sum -- "$file" |
        awk '{print $1}'
    )"
  fi

  end="$(date +%s)"
  elapsed=$(( end - start ))

  after="$(stat -c '%s:%Y:%i' -- "$file")"

  printf '\n========================================\n'
  printf ' SHA-256\n'
  printf '========================================\n'

  printf '%s  %s\n' \
    "$hash" \
    "$(basename "$file")"

  printf '\nTamanho: %s\n' "$hsize"
  printf 'Tempo:   %s\n' "$(fmt_seconds "$elapsed")"

  if (( elapsed > 0 )); then
    avg_bps=$(( size / elapsed ))
    avg_human="$(human_bytes "$avg_bps")"

    printf 'Média:   %s/s\n' "$avg_human"
  fi

  if [ "$before" = "$after" ]; then
    printf 'Fonte:   PASS - metadados estáveis durante a leitura\n'
  else
    printf 'Fonte:   WARN - tamanho/mtime/inode mudou durante o hash\n' >&2
  fi

  printf '\nSalvar sidecar .sha256? [s/N] '
  IFS= read -r answer

  case "${answer,,}" in
    s|sim|y|yes)
      local default_sidecar sidecar sidecar_dir

      default_sidecar="$PWD/$(basename "$file").sha256"

      printf 'Destino [%s]: ' "$default_sidecar"
      IFS= read -r sidecar

      sidecar="${sidecar:-$default_sidecar}"
      sidecar="${sidecar/#\~/$HOME}"
      if [ -d "$sidecar" ]; then
        sidecar="${sidecar%/}/$(basename "$file").sha256"
      elif [[ "$sidecar" == */ ]]; then
        die "diretório de destino não existe: $sidecar"
      fi
      sidecar_dir="$(dirname "$sidecar")"

      [ -d "$sidecar_dir" ] ||
        die "diretório de destino não existe: $sidecar_dir"

      if [ -e "$sidecar" ]; then
        printf 'Sidecar já existe. Sobrescrever? [s/N] '
        IFS= read -r answer

        case "${answer,,}" in
          s|sim|y|yes)
            ;;
          *)
            printf 'Sidecar não salvo.\n'
            return 0
            ;;
        esac
      fi

      printf '%s  %s\n' \
        "$hash" \
        "$(basename "$file")" \
        > "$sidecar"

      printf '[OK] Sidecar salvo em: %s\n' "$sidecar"
      ;;

    *)
      printf 'Sidecar não salvo.\n'
      ;;
  esac
}

main() {
  case "${1:-}" in
    -h|--help)
      usage
      exit 0
      ;;

    --version)
      printf 'nori-sha256 %s\n' "$VERSION"
      exit 0
      ;;

    --uninstall)
      uninstall_self
      exit 0
      ;;
  esac

  need_cmd sha256sum
  need_cmd stat
  need_cmd find
  need_cmd sort
  need_cmd awk

  [ "$#" -le 1 ] ||
    die "use zero argumentos ou um caminho de arquivo."

  banner

  local file

  if [ "$#" -eq 1 ]; then
    file="$1"
  else
    SELECTED_FILE=""
    select_file_interactive
    file="$SELECTED_FILE"
  fi

  hash_file "$file"
}

main "$@"
NORI_SHA256_EOF

chmod 0755 "$TARGET"

echo
echo "===== VALIDAÇÃO ====="
ls -lh "$TARGET"
"$TARGET" --help >/dev/null
"$TARGET" --version >/dev/null

echo "[OK] nori-sha256 instalado / installed."

if [ "$TARGET_DIR" = "$HOME/.local/bin" ]; then
  case ":$PATH:" in
    *":$TARGET_DIR:"*)
      echo "[OK] $TARGET_DIR já está no PATH. Pode invocar direto: nori-sha256"
      ;;
    *)
      PATH_LINE='export PATH="$HOME/.local/bin:$PATH"'
      UPDATED_RC=""

      for rc_file in "$HOME/.bashrc" "$HOME/.zshrc"; do
        if [ -f "$rc_file" ] || [ "$rc_file" = "$HOME/.bashrc" ]; then
          touch "$rc_file"
          if ! grep -Fq '$HOME/.local/bin' "$rc_file" && ! grep -Fq "$TARGET_DIR" "$rc_file"; then
            {
              echo ""
              echo "# Added by nori-sha256 installer"
              echo "$PATH_LINE"
            } >> "$rc_file"
            UPDATED_RC="$UPDATED_RC $rc_file"
          fi
        fi
      done

      echo
      if [ -n "$UPDATED_RC" ]; then
        echo "[OK] PATH configurado automaticamente em:$UPDATED_RC"
      else
        echo "[INFO] $TARGET_DIR já estava no arquivo de profile, mas ainda não ativo nesta sessão."
      fi
      echo "[INFO] Para usar imediatamente nesta aba do terminal, rode:"
      echo "  source ~/.bashrc"
      echo "  (Novos terminais já carregarão automaticamente)"
      ;;
  esac
else
  echo "[OK] Instalado globalmente em $TARGET_DIR. Pode invocar direto: nori-sha256"
fi
