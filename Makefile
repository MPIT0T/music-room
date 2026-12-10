ENV_VALUE = $(shell sed -n 's/^$(1)=//p' .env 2>/dev/null)

# Address put in the email links: the one in .env, else this computer's name
APP_BASE_URL := $(or $(call ENV_VALUE,APP_BASE_URL),http://$(shell hostname -f 2>/dev/null || hostname):3000)

COMPOSE := APP_BASE_URL='$(APP_BASE_URL)' docker compose --project-directory . -f infra/compose.yml

# First Android device connected (phone or emulator), else Chrome. Override: make mobile d=chrome
d ?= $(or $(shell adb devices 2>/dev/null | awk 'NR>1 && $$2=="device" {print $$1; exit}'),chrome)

.DEFAULT_GOAL := help
.PHONY: help up down seed mobile fclean re

help: ## Lists the commands
	@grep -hE '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-8s %s\n", $$1, $$2}'

.env:
	cp .env.example .env
	for v in DB_PASSWORD DB_ROOT_PASSWORD JWT_SECRET; do \
		sed -i.bak "s/^$$v=.*/$$v=$$(openssl rand -hex 32)/" .env; \
	done
	sed -i.bak "s/^SEED_PASSWORD=.*/SEED_PASSWORD=$$(openssl rand -hex 6)/" .env && rm .env.bak
	@echo ".env created with generated passwords: fill in JAMENDO_CLIENT_ID and the Google client IDs."

up: .env ## Builds and starts the stack, then applies the DB migrations
	$(COMPOSE) up -d --build --wait
	$(COMPOSE) exec api npm run migrate

down: ## Stops the stack, the data is kept
	$(COMPOSE) down --remove-orphans

seed: ## Adds the demo data: 4 users (password = SEED_PASSWORD in .env), 2 rooms
	$(COMPOSE) exec api node src/db/seed.js

mobile: ## Runs the app on the connected Android device, else in Chrome
	@# The phone reaches the API on its own localhost:3000; ignored without adb
	-@adb reverse tcp:3000 tcp:3000 >/dev/null 2>&1
	@# Fixed web port: Google only accepts the origins declared in the OAuth client
	cd mobile && flutter run -d $(d) --web-port 5000 --dart-define=GOOGLE_CLIENT_ID_WEB=$(call ENV_VALUE,GOOGLE_CLIENT_ID_WEB)

fclean: ## Deletes the containers, the DB data, the images and the app build (asks first)
	@printf "Deletes the containers, the DB data, the images and the app build. Continue? [y/N] " && read ans && [ "$$ans" = "y" ]
	$(COMPOSE) down -v --rmi local --remove-orphans
	-cd mobile && flutter clean

re: fclean ## fclean, then up
	$(MAKE) up
