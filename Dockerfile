FROM ghcr.io/open-webui/open-webui:main

ENV HOST=0.0.0.0
ENV WEBUI_NAME="Simon's AI Assistant"
ENV ENABLE_SIGNUP=true
ENV DEFAULT_USER_ROLE=admin
ENV ENABLE_COMMUNITY_SHARING=false

CMD ["bash", "-c", "cd /app/backend && uvicorn main:app --host 0.0.0.0 --port ${PORT:-8080}"]
