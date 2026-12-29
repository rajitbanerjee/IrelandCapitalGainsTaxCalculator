.PHONY: app test cli clean

app:
	./scripts/build-app.sh

test:
	swift run -c debug cgt-selftest

cli:
	swift build -c release --product ie-cgt

clean:
	rm -rf .build dist
