set PATH /home/sage/.local/bin $PATH
set PATH /home/sage/sage/local/bin $PATH
set PATH /home/sage/sage/local/var/lib/sage/venv/bin/ $PATH
alias bat=batcat

# 修復 VS Code PYTHONSTARTUP 問題
if not test -f "$PYTHONSTARTUP"
    set -e PYTHONSTARTUP
end

oh-my-posh init fish --config /home/sage/cccat.omp.json | source