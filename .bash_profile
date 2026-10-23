#
# ~/.bash_profile
#

[[ -f ~/.bashrc ]] && . ~/.bashrc


# Added by Antigravity CLI installer
export PATH="/home/ELECTRO/.local/bin:$PATH"
# >>> Photon CLI >>>
case ":$PATH:" in
  *:'/home/ELECTRO/.photon/bin':*) ;;
  *) export PATH="$PATH":'/home/ELECTRO/.photon/bin' ;;
esac
# <<< Photon CLI <<<

# Added by LM Studio CLI (lms)
export PATH="$PATH:/home/ELECTRO/.lmstudio/bin"
# End of LM Studio CLI section

