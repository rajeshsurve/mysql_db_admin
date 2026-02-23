#!/usr/bin/bash

DIR=`dirname $0`
PRG=`basename $0`
THIS_HOST=$(hostname -s)
THIS_DOMAIN=$(hostname | awk -F. '{ print $2 }')

substr=$( echo $THIS_HOST | cut -d "-" -f 2)
binlog_pattern="${substr}-bin"
USAGE="$prg -t <table_list> -d <database_list>"

function log
{
  echo "`mysql -NB -e "SELECT DATE_FORMAT(now(), '%m/%d %H:%i:%s');"` $1"
}

. $DIR/admin.cnf


# Parse the command line arguments:
while getopts b:p:h c ; do
  case $c in
    b)  backup_dir="${OPTARG}" ;;
    p)  binlog_pattern="${OPTARG}" ;;
    h)  echo "" ; echo "$USAGE"; echo "" ; exit 0 ;;
    *)  echo "$USAGE" ; exit 2 ;;
  esac
done


bdir=$backup_dir/binlog 
cd /app/mysql/log/ 

log "Cleanup older binlogs than 7 days ..."
find $bdir -name "*$binlog_pattern.*" -mtime +7 | xargs rm -f

log "Starting backups ..."
ls *${binlog_pattern}.[0-9]* | head --lines=-1 | while read f ; do 
    if [ ! -s $bdir/$f.gz ] ; then 
        log "Backing up $f ..." 
        gzip -c $f > $bdir/$f.gz
    fi 
done 

log "done."

exit 0

