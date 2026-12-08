.PHONY: lint yamllint ansible-lint syntax test-fedora test-ubuntu test-debian test-rocky test-arch

PLAYBOOKS := setup_workstation.yml setup_wsl.yml vanillaos_system.yml vanillaos_user.yml vanillaos_containers.yml

yamllint:
	yamllint .

ansible-lint:
	ansible-lint $(PLAYBOOKS)

syntax:
	@for pb in $(PLAYBOOKS); do \
		echo "==> Syntax checking $$pb"; \
		ansible-playbook --syntax-check "$$pb"; \
	done

lint: yamllint ansible-lint syntax

test-fedora:
	MOLECULE_IMAGE=geerlingguy/docker-fedora42-ansible:latest molecule test

test-ubuntu:
	MOLECULE_IMAGE=geerlingguy/docker-ubuntu2404-ansible:latest molecule test

test-debian:
	MOLECULE_IMAGE=geerlingguy/docker-debian12-ansible:latest molecule test

test-rocky:
	MOLECULE_IMAGE=geerlingguy/docker-rockylinux9-ansible:latest molecule test

test-arch:
	MOLECULE_IMAGE=archlinux:latest molecule test
