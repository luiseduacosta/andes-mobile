PYTHON ?= python3
PYTHONPATH := $(CURDIR)/tooling
CORPUS_DIR ?= ../corpus_md
NAME ?= andes_corpus

.PHONY: test demo package verify flutter-bootstrap flutter-analyze flutter-test run-linux run-android enable-kvm

test:
	PYTHONPATH="$(PYTHONPATH)" $(PYTHON) -m unittest discover -s tests -v

demo:
	$(PYTHON) scripts/generate_demo_fixture.py

package:
	PYTHONPATH="$(PYTHONPATH)" $(PYTHON) -m andes_pipeline build \
		--corpus "$(CORPUS_DIR)" \
		--out data/dist \
		--keep-sqlite data/work/corpus_index.sqlite \
		--name "$(NAME)"

verify:
	@latest=$$(ls -t data/dist/*.zip 2>/dev/null | head -1); \
	if [ -z "$$latest" ]; then echo "No package found in data/dist"; exit 1; fi; \
	PYTHONPATH="$(PYTHONPATH)" $(PYTHON) -m andes_pipeline verify "$$latest"

flutter-bootstrap:
	./scripts/bootstrap_flutter.sh

flutter-analyze:
	cd app && flutter analyze

flutter-test:
	cd app && flutter test

run-linux:
	./scripts/run_linux.sh

run-android:
	./scripts/run_android.sh

enable-kvm:
	sudo ./scripts/enable_kvm.sh
