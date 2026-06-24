#!/usr/bin/make -f
# De osmx-adiff-builder (CC0). Fusiona stage-data/split-adiffs/*/ -> bucket-data/changesets/*.adiff
# (gzip). Único cambio Custom-OSM: el curl de metadata apunta al OSM local (web), no al público.

.PHONY: all
.ONESHELL:
.SECONDEXPANSION:

MAKEDIR := $(dir $(realpath $(lastword $(MAKEFILE_LIST))))

all: changesets

changesets: $(shell find stage-data/split-adiffs/ -mindepth 1 -type d -printf 'stage-data/changesets/%P.adiff.md5\n')

stage-data/changesets/%.adiff.md5: $$(wildcard stage-data/split-adiffs/%/*)
	tmpfile=$$(mktemp)
	merge_adiffs.py $^ | xmlstarlet format > $$tmpfile
	if [ -s $$tmpfile ]; then
		md5sum < $$tmpfile > $@
		gzip -c < $$tmpfile > $$tmpfile.gz
		mv $$tmpfile.gz bucket-data/changesets/$*.adiff && rm $$tmpfile
	fi

metadatas: $(shell find stage-data/split-adiffs/ -mindepth 1 -type d -printf '%p/metadata.xml\n')

stage-data/split-adiffs/%/metadata.xml:
	curl -sL http://web/api/0.6/changeset/$* -o $@
