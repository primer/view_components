vite: cd demo && exec script/start-vite
css: cd demo && exec script/start-css
web: cd demo; if [ -n "${PRIMER_DEV_CONTAINER:-}" ] && [ -z "${CI:-}" ]; then ../script/wait-for-lookbook-assets || exit; fi; exec bin/rails s -p 4000
