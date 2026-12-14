FROM golang:1.24-alpine AS build
WORKDIR /src
COPY go.mod main.go ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /echo .

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /echo /echo
EXPOSE 8080 8443
USER 65532:65532
ENTRYPOINT ["/echo"]
