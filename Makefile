.PHONY: ping check syntax

# A personal ansible.cfg would replace ours and its strict host key check.
export ANSIBLE_CONFIG := $(CURDIR)/ansible.cfg
unexport ANSIBLE_HOST_KEY_CHECKING

ping:
	ansible anders -m ansible.windows.win_ping

check:
	ansible-playbook --check --limit anders plays/bootstrap_win.yaml

syntax:
	ansible-playbook --syntax-check plays/*.yaml
