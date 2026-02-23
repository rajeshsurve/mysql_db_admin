#!/usr/bin/bash

DIR=`dirname $0`
PRG=`basename $0`
TMP=/tmp/$PRG.$$.tmp
RC=0
THIS_HOST=$(hostname -s)
THIS_DOMAIN=$(hostname | awk -F. '{ print $2 }')

basedate=$1
if [ ! $basedate ] ; then
  basedate=$(mysql -NB -e "SELECT DATE_FORMAT(now(), '%Y%m%d')")
fi

dumpopts="--routines --triggers --skip-lock-tables --no-create-db"

today=$(mysql -NB -e "SELECT DATE_FORMAT($basedate, '%Y%m%d')")
yday=$(mysql -NB -e "SELECT DATE_FORMAT(date_add($basedate, interval -1 day), '%Y%m%d')")
prior=$(mysql -NB -e "SELECT DATE_FORMAT(date_add($basedate, interval -2 day), '%Y%m%d')")
weekday=$(mysql -NB -e "select weekday($basedate) + 1")
thisweek=$(mysql -NB -e "SELECT DATE_FORMAT(date_add($basedate, interval -$weekday day), '%Y%m%d')")
thismonth=$(mysql -NB -e "SELECT DATE_FORMAT($basedate, '%Y%m')")

backup_DIR=/nas1/backups/db/revv/archive
fastDIR=/ssd
table_exclude="nothing"
db_exclude_base="information_schema|performance_schema|lost\+found"

# Override default parameters
. $DIR/admin.cnf

# Start job run
. $DIR/admin.fnc
TARGET_HOST=$(echo $DB_HOST | awk -F. '{ print $1 }')
TARGET_DOMAIN=$(echo $DB_HOST | awk -F. '{ print $2 }')
if [ "$TARGET_DOMAIN" == "" ] ; then
  TARGET_DOMAIN=$THIS_DOMAIN
fi
echo $DIR/get_job_id.sh ${THIS_HOST}.$THIS_DOMAIN ${TARGET_HOST}.$TARGET_DOMAIN $PRG \"$@\" >$TMP
#cat $TMP
chmod 755 $TMP
JOB_ID=$($TMP)
RUN_ID=0
if [ $JOB_ID -gt 0 ] ; then
  RUN_ID=$(start_run $JOB_ID 2>/dev/null)
  RUN_CLAUSE="(job_id=$JOB_ID,run_id=$RUN_ID)"
fi
. $DIR/admin.fnc

trap 'log "done."; end_run $RUN_ID $RC; rm -f ${TMP}* ; exit' 0 1 2 3 9 15 19 23 24

mysql="mysql --skip-column-names"

echo "============================================="
log "Starting $PRG $RUN_CLAUSE"

if [ "$db_exclude" != "" ] ; then
  db_exclude="${db_exclude_base}|$db_exclude"
else
  db_exclude="${db_exclude_base}"
fi

# Stop the slave
#echo "stop slave; " | $mysql > $TMP 2>&1
#
#if [ $? -ne 0 ] ; then
#   ( echo "Stop slave command failed" ; head $TMP ) |
#   mail -s "MySQL Backup Error on `hostname`" $RECIPIENTS
#   rm $TMP
#   exit 1
#fi


backup_dir="${backup_dir}/archive"

if [ "$backup_dir_tmp" != "" ] ; then
  bdir=$backup_dir_tmp
else
  bdir=$backup_dir
fi

# Create the target directory
mkdir -p $bdir/$today 2>/dev/null
#rm -f $bdir/$today/*
log "backing up to $bdir/$today ..."

sql="show databases"
db_list=$(echo $sql | $mysql | egrep -vi "$db_exclude")

if [ "$db_list" != "" ] ; then
  STEP1_RUN_ID=$(start_step $RUN_ID "DATABASES")
  log "DATABASES... "
  for db in $db_list ; do
    log "  dumping $db ..." $STEP1_RUN_ID
    mysqldump $dumpopts $db | gzip -c > $bdir/$today/$db.db.sql.gz
    if [ $? -gt 0 ] ; then RC=1; break; fi
  done
  end_run $STEP1_RUN_ID $RC ; RC=0
  
  echo ""
  STEP2_RUN_ID=$(start_step $RUN_ID "DATABASES (structure only)")
  log "DATABASES (structure only)... "
  for db in $db_list ; do
    log "  dumping $db structure to $db.dbstruct.sql ..." $STEP2_RUN_ID
    mysqldump $dumpopts --no-data $db | gzip -c > $bdir/$today/$db.dbstruct.sql.gz
    if [ $? -gt 0 ] ; then RC=1; break; fi
  done
  end_run $STEP2_RUN_ID $RC ; RC=0

  if [ "$backup_dir_tmp" != "" ] ; then
    log "  moving $bdir/$today to $backup_dir ..."
    mv $bdir/$today $backup_dir
  fi
fi

$mysql -e "$table_query" > $TMP.tables
if [ -s $TMP.tables ] ; then
  echo ""
  STEP_NAME="TABLES"
  STEP3_RUN_ID=$(start_step $RUN_ID "$STEP_NAME")
  log "$STEP_NAME ..."
  cat $TMP.tables | egrep -v "$table_exclude" | while read T ; do
    log "  dumping $T ..." $STEP3_RUN_ID
    DB=$(echo $T | awk -F. '{ print $1 }')
    TAB=$(echo $T | awk -F. '{ print $2 }')
    mysqldump --add-drop-table $DB $TAB | gzip -c > $backup_dir/$today/$DB.$TAB.table.sql.gz
    #if [ $? -gt 0 ] ; then RC=1; break; fi
  done
  end_run $STEP3_RUN_ID $RC ; RC=0
fi

if [ "${MERGE_DB_LIST}${MERGE_TABLE_LIST}" != "" ] ; then
  echo ""
  STEP_NAME="MERGE TABLES"
  STEP4_RUN_ID=$(start_step $RUN_ID "$STEP_NAME")
  log "$STEP_NAME ..."
  #echo $merge_table_list 
  for db in $MERGE_DB_LIST ; do
    log "  dumping merge tables for $db ..." $STEP4_RUN_ID
    sql="select table_name from information_schema.tables where table_schema='$db' and engine='mrg_myisam'"
    merge_table_list=$(echo $sql | $mysql )
    mysqldump $dumpopts -f --add-drop-table $db $merge_table_list | gzip -c > $backup_dir/$today/$db.merge.sql.gz
  done
  for dbtab in $MERGE_TABLE_LIST ; do
    log "  dumping merge tables for $dbtab ..." $STEP4_RUN_ID
    db=$(echo $dbtab | awk -F. '{ print $1 }')
    table=$(echo $dbtab | awk -F. '{ print $2 }')
    mysqldump -f --add-drop-table $db $table | gzip -c > $backup_dir/$today/$db.$table.merge.sql.gz
    if [ $? -gt 0 ] ; then RC=1; break; fi
  done
  end_run $STEP4_RUN_ID $RC ; RC=0
fi

## Record the replication coordinates
#echo "show slave status \G " | $mysql > $backup_dir/$today/slave.info 2>&1

## Start the slave
#echo "start slave; " | $mysql > $TMP 2>&1
#
#if [ $? -ne 0 ] ; then
#   ( echo "Start slave command failed" ; head $TMP ) |
#   mail -s "MySQL Backup Error on `hostname`" $recipients
#   exit 1
#fi

exit 0

