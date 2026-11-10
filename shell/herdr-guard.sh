# Source this from ~/.bashrc / ~/.zshrc (install.sh does it for you).
# herdr_inside succeeds (0) when the current shell runs inside a Herdr terminal
# (HC_TERMINAL_ID or HERDR_ENV is set), so tmux is not nested in Herdr.
#
# If you auto-start tmux in your rc file, wrap it like this:
#   herdr_inside || tmux new-session -A -s main
herdr_inside() {
  [ -n "${HC_TERMINAL_ID:-}" ] || [ -n "${HERDR_ENV:-}" ]
}
