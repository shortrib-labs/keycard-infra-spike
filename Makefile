.PHONY: plan apply

# Extra flags: make plan ARGS="-out=spike.tfplan"
plan:
	keycard run -- terraform plan $(ARGS)

# Applies without asking for confirmation: run make plan first.
apply:
	keycard run -- terraform apply -auto-approve $(ARGS)
