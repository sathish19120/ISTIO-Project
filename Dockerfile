FROM python:3.12-alpine
RUN apk upgrade --no-cache krb5-libs

WORKDIR /app
COPY src/ /app/
USER 10001:10001
EXPOSE 8080
CMD ["python", "-u", "/app/app.py"]
