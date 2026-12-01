#!/usr/bin/env bash

download_release_asset() {
    local url="$1" destination="$2"
    shift 2
    local attempt status request_url="$url"

    for attempt in 1 2 3; do
        if status="$(curl --fail --location --silent --show-error \
            --write-out '%{http_code}' --output "$destination" "$@" -- "$request_url")"; then
            return 0
        fi
        if [[ "$status" != 618 || "$url" != https://github.com/*/releases/download/* || "$attempt" == 3 ]]; then
            return 1
        fi
        # Request a fresh redirect when GitHub's release asset endpoint returns 618.
        printf 'GitHub Release 附件下载返回 HTTP 618，正在重试（%s/2）。\n' "$attempt" >&2
        sleep "$attempt"
        request_url="$url?retry=$(date +%s%N)"
    done
}
