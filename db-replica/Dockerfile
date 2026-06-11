FROM postgres:15-alpine
COPY init-replica.sh /init-replica.sh
RUN chmod +x /init-replica.sh
EXPOSE 5432
CMD ["/init-replica.sh"]
