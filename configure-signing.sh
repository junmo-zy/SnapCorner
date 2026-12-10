#!/bin/bash
# Print the fingerprint used by codesign and Xcode. The private key stays in Keychain.
set -euo pipefail
cd "$(dirname "$0")"
export LC_ALL=C

name='Sniplite Local Code Signing'
config='LocalSigning.xcconfig'
identities=$(security find-identity -v -p codesigning)
if [[ ! -e "$config" ]]; then
    matches=$(awk -F '"' -v name="$name" '$2 == name { split($1, fields, " "); print fields[2] }' <<< "$identities")
    if ! [[ "$matches" =~ ^[0-9A-Fa-f]{40}$ ]]; then
        echo "需要唯一有效的「$name」代码签名证书和私钥。首次设置见 README 的「本机更新签名」。" >&2
        exit 1
    fi
    # Publish the complete config once, even if two builds start at the same time.
    temp=$(mktemp "./.sniplite-signing.XXXXXX")
    trap 'rm -f "$temp"' EXIT
    printf 'CODE_SIGN_IDENTITY = %s\n' "$matches" > "$temp"
    ln "$temp" "$config" 2>/dev/null || test -f "$config"
fi

setting=$(cat "$config")
if ! [[ "$setting" =~ ^CODE_SIGN_IDENTITY[[:blank:]]*=[[:blank:]]*([0-9A-Fa-f]{40})$ ]]; then
    echo "$config 应只包含 CODE_SIGN_IDENTITY = 证书的40位指纹。请检查本机签名配置。" >&2
    exit 1
fi
fingerprint=${BASH_REMATCH[1]}
if ! awk -v id="$fingerprint" 'toupper($2) == toupper(id) {found=1} END {exit !found}' <<< "$identities"; then
    echo "钥匙串中找不到已固定的签名身份。请恢复原证书和私钥，再构建更新。" >&2
    exit 1
fi
printf '%s\n' "$fingerprint"
