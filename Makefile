# Healthcare Claims Utilization Analysis — task runner
#
#   make install   install Python dependencies
#   make data      generate the synthetic 50k-member dataset
#   make build     load data into the DuckDB warehouse + apply schema
#   make analyze   run all SQL analyses, write CSVs + summary.md
#   make all       data -> build -> analyze
#   make clean     remove generated data, database, and outputs

MEMBERS ?= 50000
SEED    ?= 42
DB      ?= warehouse.duckdb

.PHONY: all install data build analyze clean

all: data build analyze

install:
	pip install -r requirements.txt

data:
	python src/generate_synthetic_data.py --members $(MEMBERS) --seed $(SEED) --out data

build:
	python src/build_database.py --db $(DB) --data data

analyze:
	python src/run_analysis.py --db $(DB) --sql sql --out outputs

clean:
	rm -f data/*.parquet $(DB) $(DB).wal outputs/*.csv outputs/summary.md
	@echo "Cleaned generated artifacts."
