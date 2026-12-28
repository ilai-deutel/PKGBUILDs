set script-interpreter := ['bash', '--norc', '-e', '-u', '-o', 'pipefail']

alias b := build
alias c := clean
alias p := publish
alias u := upgrade

AUR_URL := 'aur@aur.archlinux.org:'
all_packages := `find . -maxdepth 1 -type d -not -name ".*" -not -name LICENSES -printf '%P\n' | sort | xargs`

list:
    @echo {{ all_packages }}

clean +packages=all_packages:
    find {{ packages }} \
      -mindepth 1 \
      -maxdepth 1 \
      -not -name .gitignore \
      -not -name .SRCINFO \
      -not -name *.install \
      -not -name .nvchecker.toml \
      -not -name *.patch \
      -not -name LICENSE \
      -not -name LICENSES \
      -not -name PKGBUILD \
      -not -name REUSE.toml \
      -not -name list-proxy-names.rs \
      -exec rm --recursive --verbose {} +

check package:
    namcap {{ package }}/PKGBUILD
    version=$(just extract {{ package }} pkgver); if epoch=$(just extract {{ package }} epoch 2>/dev/null); then version="$epoch:$version"; fi; namcap {{ package }}/"{{ package }}-$version"-*.pkg.tar.zst

build package: && (check package)
    makepkg --dir {{ package }} --syncdeps --install --force
    makepkg --dir {{ package }} --printsrcinfo > {{ package }}/.SRCINFO

upgrade package: && (build package)
    pkgctl version upgrade {{ package }}

get-upstream-version package:
    @nvchecker --file {{ package }}/.nvchecker.toml --logger json --json-log-fd 1 | jq 'select(.level != "debug") | .version' --raw-output --exit-status

[script]
check-version package:
    upstream_version=$(just get-upstream-version {{ package }})
    current_version=$(just extract {{ package }} pkgver)
    if [[ ${current_version} = ${upstream_version} ]]; then
        echo -e "\033[0;32m{{ package }}: up to date (${current_version})\033[0m"
    else
        echo -e "\033[0;31m{{ package }}: ${current_version} → ${upstream_version}\033[0m"
    fi

check-versions:
    echo {{ all_packages }} \
    | xargs -n1 \
    | grep -Ev '(^typst$|^python-xdg$|pypiserver|-git$)' \
    | xargs -n 1 -- just --quiet check-version

publish package:
    git subtree push --gpg-sign --prefix {{ package }} "$(just repo-url {{ package }})" master
    git push origin master

[script]
extract package key:
    src_info={{ package }}/.SRCINFO
    value=$(sed --quiet 's/\s*{{ key }} = //p' "${src_info}")
    if [[ -z "$value" ]]; then
      >&2 echo "Could not find key {{ key }} in ${src_info}"
      exit 1
    fi
    echo "$value"

repo-url package:
    echo "{{ AUR_URL }}/$(just extract {{ package }} pkgbase).git"

[script]
fix-conflict package:
    git fetch "$(just repo-url {{ package }})" master
    git merge -s ours --allow-unrelated-histories --no-commit FETCH_HEAD
    git commit -m "{{ package }} subtree sync" -m "git-subtree-dir: {{ package }}" -m "git-subtree-split: $(git rev-parse FETCH_HEAD)"
