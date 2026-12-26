.PHONY: ping check syntax

ping:
	ansible anders -m ansible.windows.win_ping

check:
	ansible-playbook --check --limit anders plays/bootstrap_win.yaml

syntax:
	ansible-playbook --syntax-check plays/*.yaml
