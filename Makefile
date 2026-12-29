.PHONY: app dmg test cli clean

app:
	./scripts/build-app.sh

dmg: app
	./scripts/make-dmg.sh

test:
	swift run -c debug cgt-selftest

cli:
	swift build -c release --product ie-cgt

clean:
	rm -rf .build dist
