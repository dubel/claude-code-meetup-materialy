# Demo na scenę: „Przestań klikać Yes”.
# Jedna komenda na akt: reset katalogu aktu, czysty ekran, Claude z gotowym promptem.
# Logika i prompty są w stage.sh (systemowy make na macOS to 3.81, bez .ONESHELL).
#
#   cd demo/hooki && make      lista targetów
#   make clean                 świeże kopie act1…act5 w ~/meetup-demo
#   make act1 … make act5      akty 1–4 i Code Mode (act5)
#   make clean-ship            UWAGA: zakłada/resetuje publiczne repo <twój login>/ship-demo na GitHubie
#   make ship                  demo /ship (potem wpisz /ship sam)
#
#   RESET=0 make act2          start bez resetu katalogu
#   CLAUDE=echo make act1      pokazuje komendę zamiast uruchamiać Claude'a

STAGE := $(CURDIR)/stage.sh
.DEFAULT_GOAL := help

.PHONY: help act1 act2 act3 act4 act5 continue-act1 continue-act2 continue-act3 continue-act4 continue-act5 \
        act1-dummy act2-dummy act3-dummy act4-dummy act5-dummy ship-dummy \
        ship ship-pr clean clean-acts clean-ship trust check status config smoke

help: ## ta lista
	@echo "Demo „Przestań klikać Yes” (katalogi: $${DEMO:-$$HOME/meetup-demo})"
	@echo
	@grep -E '^[a-zA-Z0-9-]+:.*## ' $(MAKEFILE_LIST) | sed -E 's/:[^#]*## /|/' | awk -F'|' '{printf "  make %-16s %s\n", $$1, $$2}'
	@echo
	@echo "Na scenie: make act1 → act2 → act3 → act4 → act5 → ship. Wyjście z Claude'a: /exit."

act1: ## Akt 1: rm zablokowany → Claude sam przenosi do .trash
	@$(STAGE) $@
act2: ## Akt 2: commit przy czerwonym teście zablokowany
	@$(STAGE) $@
act3: ## Akt 3: .env poza zasięgiem
	@$(STAGE) $@
act4: ## Akt 4: praca bez klikania, stop na git push (kliknij Yes)
	@$(STAGE) $@
act5: ## Code Mode: hook w środku skryptu (potem Ctrl+O)
	@$(STAGE) $@

continue-act1 continue-act2 continue-act3 continue-act4 continue-act5:
	@$(STAGE) $@
continue-actN: ## (continue-act1…5) wróć do ostatniej sesji aktu, bez resetu
	@echo "Użyj: make continue-act1 … continue-act5"

act1-dummy act2-dummy act3-dummy act4-dummy act5-dummy ship-dummy:
	@$(STAGE) $@
actN-dummy: ## (act1-dummy…act5-dummy, ship-dummy) PLAN B offline: odtworzenie bez sieci i bez Claude'a
	@echo "Użyj: make act1-dummy … act5-dummy albo make ship-dummy"

ship: ## /ship: Claude robi gałąź discount + commit, potem TY wpisujesz /ship
	@$(STAGE) $@
ship-pr: ## otwórz PR z demo /ship w przeglądarce
	@$(STAGE) $@

clean: clean-acts ## świeże act1…act5 (ship-demo osobno: make clean-ship)
clean-acts: ## świeże kopie act1…act5 (lokalnie, < 1 s)
	@$(STAGE) $@
clean-ship: ## zakłada/resetuje PUBLICZNE repo <login>/ship-demo na Twoim GitHubie (CI, ochrona main)
	@$(STAGE) $@

trust: ## raz przed występem: trust w każdym katalogu + włączenie Code Mode
	@$(STAGE) $@
check: ## preflight: wersje, logowanie, świeżość katalogów, trust, ship-demo
	@$(STAGE) $@
status: ## co zostało po aktach: commity, .trash, testy
	@$(STAGE) $@
config: ## pokaż settings.json i hook (slajdy 6a/6b na żywo)
	@$(STAGE) $@
smoke: ## próba bez sceny: akty 1–3 headless, ~5 min, ok. 1 USD
	@$(STAGE) $@
