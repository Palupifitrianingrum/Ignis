# Image untuk Ignis.Api (dipakai Fly.io). Build dari root repo: docker build -t ignis-api .
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY Ignis.Shared/Ignis.Shared.csproj Ignis.Shared/
COPY Ignis.Api/Ignis.Api.csproj Ignis.Api/
RUN dotnet restore Ignis.Api/Ignis.Api.csproj
COPY Ignis.Shared/ Ignis.Shared/
COPY Ignis.Api/ Ignis.Api/
RUN dotnet publish Ignis.Api/Ignis.Api.csproj -c Release -o /app --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS final
WORKDIR /app
COPY --from=build /app .
# Di belakang proxy Fly: percayai X-Forwarded-For/Proto supaya pembatas laju per IP melihat IP klien, bukan IP proxy.
ENV ASPNETCORE_FORWARDEDHEADERS_ENABLED=true \
    ASPNETCORE_HTTP_PORTS=8080 \
    DataProtection__KeysPath=/data/keys
EXPOSE 8080
ENTRYPOINT ["dotnet", "Ignis.Api.dll"]
