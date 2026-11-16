# Copyright (C) 2026 Axe's Era Enterprises. https://www.gauharaxe.org
# Sourced from /etc/profile for login shells.
if [ -n "$PS1" ]; then
    export PS1='aios:\w# '
    echo "AI Native OS, by Axe's Era Enterprises"
    echo "Type 'aios status' or 'aios ask'. Halt with 'poweroff -f'."
fi
