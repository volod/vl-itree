# shellcheck shell=bash
#
# Pinned images: preload from the tarball cache, pull and cache, and prune
# what earlier pins left behind. Loaded by scripts/itree.sh after
# scripts/lib/common.sh; do not execute it.

# itree_cache_tar REPO TAG DIGEST: cache file of a pinned image. The name
# carries the tag and a digest prefix, so a new pin never reuses an old
# tarball.
itree_cache_tar() {
  local short
  short="$(printf '%.12s' "${3#sha256:}")"
  printf '%s/%s_%s_%s.tar\n' "$ITREE_IMAGES_CACHE_DIR" "$(printf '%s' "$1" | tr '/' '_')" "$2" "$short"
}

ensure_image() {
  local repo="$1" tag="$2" digest="$3"
  local ref="$repo:$tag@$digest" tar_path
  tar_path="$(itree_cache_tar "$repo" "$tag" "$digest")"

  if docker image inspect "$ref" >/dev/null 2>&1; then
    return 0
  fi

  if [ -f "$tar_path" ]; then
    log "Loading cached image $repo:$tag from $(basename "$tar_path")"
    if docker load -i "$tar_path" >/dev/null 2>&1 && docker image inspect "$ref" >/dev/null 2>&1; then
      return 0
    fi
    err "Cached tarball for $repo:$tag cannot be matched to the pinned digest in this image store; pulling instead"
  fi

  log "Pulling image $ref"
  docker pull "$ref"
  docker tag "$ref" "$repo:$tag"
  log "Saving image to cache: $(basename "$tar_path")"
  mkdir -p "$ITREE_IMAGES_CACHE_DIR"
  if docker save -o "$tar_path.partial" "$repo:$tag"; then
    mv -f "$tar_path.partial" "$tar_path"
  else
    rm -f "$tar_path.partial"
    err "Warning: failed to save $repo:$tag to cache"
  fi
}

preload_images() {
  local repo tag digest
  while read -r repo tag digest; do
    ensure_image "$repo" "$tag" "$digest"
  done <<EOF
$(itree_images)
EOF
}

# cmd_prune_images: remove cached tarballs that match no current pin, and
# InvenTree images other than the pinned one that no container uses. Images
# of the other repositories (postgres, redis, caddy) are left alone: other
# projects on the host may use the same tags.
cmd_prune_images() {
  local repo tag digest keep="" f id ref pinned_id inventree_repo removed=0
  require_tools
  itree_render lenient >/dev/null || exit 1
  while read -r repo tag digest; do
    keep="$keep $(itree_cache_tar "$repo" "$tag" "$digest")"
  done <<EOF
$(itree_images)
EOF
  if [ -d "$ITREE_IMAGES_CACHE_DIR" ]; then
    for f in "$ITREE_IMAGES_CACHE_DIR"/*.tar "$ITREE_IMAGES_CACHE_DIR"/*.tar.partial; do
      [ -e "$f" ] || continue
      case " $keep " in
        *" $f "*) continue ;;
      esac
      rm -f "$f"
      log "Removed cached tarball $(basename "$f")"
      removed=$((removed + 1))
    done
  fi

  inventree_repo="$(itree_image_repo INVENTREE)"
  pinned_id="$(docker image inspect -f '{{.Id}}' "$(itree_inventree_ref)" 2>/dev/null || true)"
  while read -r id ref; do
    [ -n "$id" ] || continue
    [ "$id" != "$pinned_id" ] || continue
    if [ -n "$(docker ps -aq --filter "ancestor=$id" 2>/dev/null)" ]; then
      log "Keeping $ref (a container uses it)"
      continue
    fi
    case "$ref" in
      *:'<none>') ref="$id" ;;
    esac
    if docker image rm "$ref" >/dev/null; then
      log "Removed image $ref"
      removed=$((removed + 1))
    fi
  done <<EOF
$(docker image ls --no-trunc --format '{{.ID}} {{.Repository}}:{{.Tag}}' "$inventree_repo" 2>/dev/null)
EOF
  log "Pruned $removed item(s). Kept the pinned images: make version"
}
