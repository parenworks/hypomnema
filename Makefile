.PHONY: test test-web image desktop test-desktop install-desktop
test:
	bin/hypo test
	python3 tests/terminal.py
	python3 tests/workflows.py
	python3 tests/applications.py
	python3 tests/development.py
	python3 tests/planning.py
	python3 tests/portfolio.py
	python3 tests/finance.py
	python3 tests/research.py
	python3 tests/billing.py
	python3 tests/publishing.py
	python3 tests/correspondence.py
	python3 tests/migration.py

test-web:
	python3 tests/web.py
	python3 tests/tailnet.py
	python3 tests/portal.py

image:
	bin/build-image

desktop: image
	desktop/bin/build

test-desktop: image
	desktop/bin/test

install-desktop: desktop
	cmake --install desktop/build --prefix "$(HOME)/.local"
