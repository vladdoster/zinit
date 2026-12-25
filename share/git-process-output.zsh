#!/usr/bin/env zsh
#
# Copyright (c) 2016-2020 Sebastian Gniazdowski and contributors
# Copyright (c) 2021-2022 zdharma-continuum and contributors

emulate -LR zsh

setopt typesetsilent extendedglob warncreateglobal

typeset -gi COLS ttyfd tty last_pr=-1
# a redraw is only readable on a terminal
[[ -t 1 ]] && tty=1
typeset -gF cols_time
# inside $(...) fd 1 is a pipe, so keep a copy of the terminal
exec {ttyfd}>&1

read_cols() {
  local -a size
  # IFS is empty below, so split on the space by hand
  size=( ${(s: :)"$(command stty size 0<&$ttyfd 2>/dev/null)"} )
  COLS=${size[2]:-$(command tput cols 2>/dev/null)}
  (( COLS < 10 )) && COLS=40
  cols_time=$SECONDS
}

# Credit to molovo/revolver for the ideas
progress_frames='0.1 ⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏'
integer -g cur_frame=1
typeset -F SECONDS=0 last_time=0
read_cols

# Alpine Linux doesn't have tput; FreeBSD and Dragonfly BSD have termcap
if whence tput &> /dev/null; then
  if [[ $OSTYPE == freebsd* ]] || [[ $OSTYPE == dragonfly* ]]; then
    # termcap commands
    ZINIT_CNORM='tput ve'
    ZINIT_CIVIS='tput vi'
  else
    # terminfo is more common
    ZINIT_CNORM='tput cnorm'
    ZINIT_CIVIS='tput civis'
  fi
fi

if (( $+ZINIT_CNORM && tty )); then
  trap $ZINIT_CNORM EXIT INT TERM
fi

# $1 - progress, 0 to 10
# $2 - bar width
# Code by leoj3n
timeline() {
  local -a frames_splitted
  frames_splitted=( ${(@zQ)progress_frames} )
  if (( SECONDS - last_time >= frames_splitted[1] )); then
    (( cur_frame = (cur_frame+1) % (${#frames_splitted}+1-1) ))
    (( cur_frame = cur_frame ? cur_frame : 1 ))
    last_time=$SECONDS
  fi

  integer head=$(( $1 * ($2 - 1) / 10 ))
  print -nr -- ${frames_splitted[cur_frame+1]}" "
  (( $2 > 0 )) && print -nr -- $'\e[38;5;183m'"${(l:head::█:):-}█${(l:$2-1-head::░:):-}"$'\e[39m'" "
}

# Draws the spinner, the bar and the counters on one line that fits the terminal.
# $1 - progress, 0 to 10
draw_line() {
  local -a names vals
  local active drop text shown
  integer i idx bar left
  # zsh holds a WINCH trap back while this loop reads, so poll once a second
  (( SECONDS - cols_time >= 1 )) && read_cols
  names=( OBJ PACK )
  vals=( ${${${(M)have_1_counting:#1}:+$counting_1}:-...} $total_packed_2/$total_2 )
  (( have_5_compress )) && { names+=( COMPR ) vals+=( $compress_5% ) active=COMPR }
  (( have_3_receiving )) && { names+=( REC ) vals+=( $receiving_3% ) active=REC }
  (( have_4_deltas )) && { names+=( RES ) vals+=( $deltas_4% ) active=RES }

  # Fields go in this order until a bar of 10 columns fits.
  for drop in '' PACK COMPR OBJ; do
    idx=${names[(I)$drop]}
    (( idx )) && { names[idx]=() vals[idx]=() }
    text=
    for (( i = 1; i <= ${#names}; i++ )); do
      text+=${text:+, }"$names[i]: $vals[i]"
    done
    # 3 columns hold the spinner and the spaces around the bar
    (( left = COLS - 1 - 3 - ${#text}, bar = COLS / 3 ))
    (( bar > left )) && bar=left
    (( bar >= 10 )) && break
  done
  if (( bar < 0 )); then
    names=() vals=() bar=$(( COLS > 13 ? 10 : 0 ))
  fi

  (( tty )) || print -rn -- $'\r'
  timeline $1 $bar
  for (( i = 1; i <= ${#names}; i++ )); do
    shown+=${shown:+, }$'\e[38;5;'${${${(M)names[i]:#$active}:+81}:-155}m$names[i]$'\e[39m'": $vals[i]"
  done
  # clear what a wider line left behind
  (( tty )) && print -nr -- $shown$'\e[K\r' || print -nr -- $shown
}

integer have_1_counting=0 have_2_total=0 have_3_receiving=0 have_4_deltas=0 have_5_compress=0
integer counting_1=0 total_2=0 total_packed_2=0 receiving_3=0 deltas_4=0 compress_5=0
integer loop_count=0

IFS=''

(( $+ZINIT_CIVIS && tty )) && [[ -n $TERM ]] && eval $ZINIT_CIVIS

if [[ -n $TERM ]]; then

  { command perl -pe 'BEGIN { $|++; $/ = \1 }; tr/\r/\n/' || gstdbuf -o0 gtr '\r' '\n' || cat } |& while read -r line; do
    (( ++ loop_count ))
    if [[ "$line" = "Cloning into"* ]]; then
      # zinit's lines start at column 0, also when a caller indents captured lines
      print -rn -- $'\r'; (( tty )) && print -rn -- $'\e[K'
      print -r -- ${line/$HOME/\~}
      continue
    elif [[ "$line" = (#i)*user*name* || "$line" = (#i)*password* ]]; then
      # zinit's lines start at column 0, also when a caller indents captured lines
      print -rn -- $'\r'; (( tty )) && print -rn -- $'\e[K'
      print -r -- ${line/$HOME/\~}
      continue
    elif [[ "$line" = remote:*~*(Counting|Total|Compressing|Enumerating)* || "$line" = fatal:* ]]; then
      # zinit's lines start at column 0, also when a caller indents captured lines
      print -rn -- $'\r'; (( tty )) && print -rn -- $'\e[K'
      print -r -- ${line/$HOME/\~}
      continue
    fi
    # "Counting objects: 100% (523/523)" holds the count after the slash
    if [[ "$line" = (#b)"remote: Counting objects:"[\ ]#[0-9]##%[\ ]#\([0-9]##/([0-9]##)\)* ]]; then
      have_1_counting=1
      counting_1="${match[1]}"
    elif [[ "$line" = (#b)"remote: Counting objects:"[\ ]#([0-9]##)(*) ]]; then
      have_1_counting=1
      counting_1="${match[1]}"
    fi
    if [[ "$line" = (#b)"remote: Enumerating objects:"[\ ]#([0-9]##)(*) ]]; then
      have_1_counting=1
      counting_1="${match[1]}"
    fi
    if [[ "$line" = (#b)*"remote: Total"[\ ]#([0-9]##)*"pack-reused"[\ ]#([0-9]##)* ]]; then
      have_2_total=1
      total_2="${match[1]}" total_packed_2="${match[2]}"
    fi
    if [[ "$line" = (#b)"Receiving objects:"[\ ]#([0-9]##)%([[:blank:]]#\(([0-9]##)/([0-9]##)\)|)* ]]; then
      have_3_receiving=1
      receiving_3="${match[1]}"
      if [[ -n "${match[2]}" ]]; then
        have_2_total=1
        total_packed_2="${match[3]}" total_2="${match[4]}"
      fi
    fi

    if [[ "$line" = (#b)"Resolving deltas:"[\ ]#([0-9]##)%* ]]; then
      have_4_deltas=1
      deltas_4="${match[1]}"
    fi

    if [[ "$line" = (#b)"remote: Compressing objects:"[\ ]#([0-9]##)"%"(*) ]]; then
      have_5_compress=1
      compress_5="${match[1]}"
    fi

    if (( loop_count >= 2 )); then
      integer pr
      (( pr = have_4_deltas ? deltas_4 / 10 : ( have_3_receiving ? receiving_3 / 10 : ( have_5_compress ? compress_5 / 10 : ((( loop_count - 1 )/14 ) % 10) + 1 )) ))
      last_pr=$pr
      (( tty )) && draw_line $pr
    fi
  done

else
  grep fatal:
fi

# without a terminal, show the final state once
(( !tty && last_pr >= 0 )) && draw_line $last_pr
print

(( $+ZINIT_CNORM && tty )) && [[ -n $TERM ]] && eval $ZINIT_CNORM

unset ZINIT_CNORM ZINIT_CIVIS

# Local Variables:
# mode: Shell-Script
# sh-indentation: 2
# indent-tabs-mode: nil
# sh-basic-offset: 2
# End:
# vim: ft=zsh sw=2 ts=2 et
