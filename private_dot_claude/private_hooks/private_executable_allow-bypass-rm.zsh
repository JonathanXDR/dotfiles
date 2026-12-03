#!/bin/zsh -f
# Approves Claude Code's "Dangerous rm operation" prompt when no removal target
# is critical by is_critical below.
#
# That prompt appears even in bypassPermissions mode, and neither allow rules
# nor a PreToolUse "allow" can approve it, but a PermissionRequest decision can.
# The payload carries no decision reason, so this hook acts only on Bash prompts
# in bypassPermissions mode that contain an rm or rmdir, and assumes the removal
# caused the prompt.
#
# Claude Code resolves relative targets against the session's start folder and
# mostly ignores an earlier cd in the same command, so its prompt can name a
# path the command never touches. This hook follows plain cd steps itself.
#
# Anything it cannot read leaves the prompt in place: expansions, globs,
# subshells, groups, heredocs, a cd it cannot place, rm reached through another
# command (xargs, sudo, bash -c, find -exec), or a missing jq. The decision
# carries no updatedInput, because Claude Code checks a rewritten command again
# and prompts anyway.
#
# Claude Code applies the decision only after every PermissionRequest hook has
# finished, so a slow one from elsewhere (GitKraken's waits about a minute)
# delays the approval.

# is_critical TARGET RECURSIVE PERMANENT
#   TARGET     absolute path, normalized without resolving symlinks. ${target:A}
#              resolves them (macOS keeps /tmp under /private/tmp).
#   RECURSIVE  1 for rm -r, -R or --recursive and for rmdir -p, else 0
#   PERMANENT  1 for command rm, /bin/rm and rmdir. 0 for plain rm, which the
#              Bash tool's shell snapshot turns into a move to the Trash for
#              files that exist.
# Returns 0 to keep the prompt for this target, 1 to let it pass.
is_critical() {
  local target=$1 recursive=$2 permanent=$3
  # TODO(user): decide which targets keep the prompt. Until then every target
  # does, so the hook approves nothing.
  return 0
}

setopt extended_glob

# Prints $1 as an absolute path read against the directory $2, or fails when it
# cannot be placed without running the shell.
resolve() {
  local p=$1 dir=$2
  [[ $p == *(\$|\`|\*|\?|\[|\{)* ]] && return 1
  case $p in
    ('~') p=$HOME ;;
    ('~/'*) p=$HOME/${p#\~/} ;;
    ('~'*) return 1 ;;
    (/*) ;;
    (*)
      [[ -n $dir ]] || return 1
      p=$dir/$p ;;
  esac
  print -r -- ${p:a}
}

# Resolves $1 against every directory the command may be in at this point.
resolve_all() {
  local dir out
  for dir in "${bases[@]}"; do
    out=$(resolve "$1" "$dir") || return 1
    print -r -- "$out"
  done
}

# Checks the simple command collected in $cur. $1 is the separator after it.
finish() {
  local sep=$1 name permanent=0 recursive=0 operands=0 word target
  local -a args targets dirs
  while [[ $cur[1] == (if|then|else|elif|do|while|until|time|\!) ]]; do shift cur; done
  while [[ $cur[1] == [A-Za-z_][A-Za-z0-9_]#=* ]]; do shift cur; done
  while [[ $cur[1] == (command|builtin|exec|noglob|nocorrect) ]]; do
    [[ $cur[1] == (command|builtin|exec) ]] && permanent=1
    shift cur
  done
  (( $#cur )) || return 0
  name=$cur[1]
  args=("${(@)cur[2,-1]}")
  cur=()

  case $name in
    (cd)
      while [[ $args[1] == -[LPe@]## ]]; do shift args; done
      [[ $args[1] == -- ]] && shift args
      # A cd in a pipeline may run in a subshell.
      if [[ $prev == ('|'|'|&') || $sep == ('|'|'|&') ]] || (( $#args > 1 )) ||
         [[ $args[1] == - ]] || ! dirs=("${(@f)$(resolve_all "${args[1]:-~}")}"); then
        bases=('')
      elif [[ $#dirs -eq 1 && -d $dirs[1] && -x $dirs[1] ]]; then
        bases=($dirs)
      else
        # The cd may fail, and the rest of the command then runs where it was.
        bases+=($dirs)
      fi ;;
    (pushd|popd)
      bases=('') ;;
    (rm|/bin/rm|rmdir|/bin/rmdir)
      [[ $name == (/bin/*|*rmdir) ]] && permanent=1
      # Option parsing stops at the first operand, as in BSD rm.
      for word in $args; do
        if (( ! operands )) && [[ $word == -- ]]; then
          operands=1
        elif (( ! operands )) && [[ $word == -?* ]]; then
          if [[ $name == *rmdir ]]; then
            [[ $word == (--parents|-[^-]#p*) ]] && recursive=1
          else
            [[ $word == (--recursive|-[^-]#[rR]*) ]] && recursive=1
          fi
        else
          operands=1
          targets+=($word)
        fi
      done
      for word in $targets; do
        dirs=("${(@f)$(resolve_all "$word")}") || exit 0
        for target in $dirs; do
          is_critical "$target" $recursive $permanent && exit 0
        done
      done
      (( $#targets )) && found=1 ;;
    (*)
      for word in $name $args; do
        [[ $word == (|*[^[:alnum:]_.-])(rm|rmdir)(|[^[:alnum:]_.-]*) ]] && exit 0
      done ;;
  esac
}

payload=$(cat)
(( $+commands[jq] )) || exit 0
[[ $(jq -r '"\(.permission_mode) \(.tool_name)"' <<<$payload) == 'bypassPermissions Bash' ]] || exit 0
cmd=$(jq -r '.tool_input.command // empty' <<<$payload)
[[ $cmd == *rm* ]] || exit 0

typeset -U bases
bases=("$(jq -r '.cwd // empty' <<<$payload)")
[[ $bases[1] == /* ]] || bases=('')

found=0 prev= redirect=0
cur=()
for word in ${(Z+C+)${cmd//$'\\\n'}}; do
  if (( redirect )); then
    redirect=0
    continue
  fi
  case $word in
    (';'|'&&'|'||'|'|'|'|&'|'&'|'&!'|'&|'|';;'|';&'|';|')
      finish $word
      prev=$word ;;
    ('('|')'|'()'|'{'|'}'|'(('|'))'|[0-9]#'<<'(|-))
      exit 0 ;;
    ([0-9]#(\<|\>|\>\>|\>\&|\<\&|\&\>|\>\>\&|\>\||\>\>\||\<\>|\<\<\<))
      redirect=1 ;;
    (*)
      cur+=("${(Q)word}") ;;
  esac
done
finish ''

(( found )) || exit 0
print -r -- '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}'
