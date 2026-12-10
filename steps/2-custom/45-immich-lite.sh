# shellcheck shell=bash
# Installer 2, step "immichlite": Immich without face recognition and smart search (lighter on a small server)
# (Format of a step file: see DEVELOPING.md. One register_step line, one step_<id> function.)
register_step immichlite 2 45 "Immich: face recognition and smart search off (saves CPU and memory)"
module_info immichlite group=apps apps="immich" desc="Immich without face recognition and smart search (lighter on a small server)"

check_immichlite() { running immich_postgres_1 && docker exec immich_postgres_1 psql -U immich -d immich -qAt -c "select value->'machineLearning'->>'enabled' from system_metadata where key='system-config'" 2>/dev/null | grep -qx false && echo installed || echo absent; }

step_immichlite() {
  head1 "${TITLE[immichlite]}"
  [ "${IMMICH_ML:-off}" = off ] || { ok "kept on (IMMICH_ML=$IMMICH_ML in the settings)"; return 0; }
  docker ps --format '{{.Names}}' | grep -qx immich_postgres_1 || { warn "Immich is not installed (or not running): nothing to do"; return 2; }
  # Immich keeps its settings in its database; only the changed ones are stored, so this adds one switch
  docker exec immich_postgres_1 psql -U immich -d immich -qAt -c \
    "insert into system_metadata (key, value) values ('system-config', '{\"machineLearning\": {\"enabled\": false}}'::jsonb)
     on conflict (key) do update set value = system_metadata.value || '{\"machineLearning\": {\"enabled\": false}}'::jsonb" >>"$LOG_FILE" 2>&1 \
    || { bad "could not change Immich's settings (see $LOG_FILE)"; return 1; }
  docker restart immich_server_1 >>"$LOG_FILE" 2>&1 && ok "Immich restarted with machine learning off"
  docker stop immich_machine-learning_1 >>"$LOG_FILE" 2>&1 && ok "its machine-learning container stopped (about 200 MB of memory freed)"
  say "  To turn it back on: Immich > Administration > Settings > Machine Learning, then restart Immich in Umbrel."
  return 0
}
