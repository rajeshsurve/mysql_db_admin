#!/usr/bin/bash
# mysql8

dir=`dirname $0`
prg=`basename $0`
tmp=$dir/$prg.$$.tmp
keep_backup_days=3
RC=0
THIS_HOST=$(hostname -s)
THIS_DOMAIN=$(hostname | awk -F. '{ print $2 }')
FORCE=0
today=$(mysql -NB -e "SELECT DATE_FORMAT(now(), '%Y%m%d')")

# Start job run
. $dir/admin.fnc
echo $dir/get_job_id.sh ${THIS_HOST}.$THIS_DOMAIN ${THIS_HOST}.$THIS_DOMAIN $prg \"$@\" >$tmp
chmod 755 $tmp
JOB_ID=$($tmp)
RUN_ID=0
if [ $JOB_ID -gt 0 ] ; then
  RUN_ID=$(start_run $JOB_ID 2>/dev/null)
  RUN_CLAUSE="(job_id=$JOB_ID,run_id=$RUN_ID)"
fi
. $dir/admin.fnc

# Override default parameters
. $dir/admin.cnf

function log
{
  echo "`mysql -NB -e "SELECT DATE_FORMAT(now(), '%m/%d %H:%i:%s');"` $1"
}

trap 'rm -f ${tmp}* ; log "done."; end_run $RUN_ID $RC; exit' 0 1 2 3 9 15 19 23 24

USAGE="xtrabckup.sh -b <backukp-dir> -F <force>"

# Parse the command line arguments:
while getopts b:F c ; do
  case $c in
    b)  backupdir="${OPTARG}" ;;
    F)  FORCE="1" ;;
    *)  echo "$USAGE" ; exit 2 ;;
  esac
done

if [ "$backupdir" == "" ] ; then
  echo ""
  echo "$USAGE"
  echo "Must specify a backupdir!"
  echo ""
  exit 1
fi



trap 'rm -f ${tmp}* ; log "done."; end_run $RUN_ID $RC; exit' 0 1 2 3 9 15 19 23 24

log "======================================="
log "Starting $prg to $backupdir $RUN_CLAUSE"

if [ "$FORCE" -eq 0 ]; then
  log "Sanity checks..."
  repl=$(mysql -e 'show slave status\G' | grep Seconds_Behind_Master | awk '{print $2}')
  if [ "$repl" == 'NULL' ] ; then
    log "Replication is broken ... exiting !"
    exit 1
  fi
  active=$($DBAMYSQL -e "SELECT active FROM dba.dba_configs WHERE key_name='prod_db_server' AND value='$HOSTNAME'")
  if [ "$active" != '1' ] ; then
    log "$HOSTNAME is not active in prod_db_server list... exiting !"
    exit 1
  fi
fi

# Drop backups except most recent 3
log "Removing old backups..."
cd $backupdir
ls -1tr xtrabackup.* | head --lines=-$(($keep_backup_days-1))
ls -1tr xtrabackup.* | head --lines=-$(($keep_backup_days-1)) | xargs rm -rf

DBS=$(mysql -NB -e "show databases" | awk '{ printf "%s ",$1 }')

# Backup
dateddir=$(mysql -NB -e "SELECT DATE_FORMAT(now(), '%d%m%Y_%H%i%S')")
log "Backing up to $backupdir/$dateddir ..."
echo "xtrabackup --databases=\"$DBS\" --no-version-check --slave-info --safe-slave-backup --backup --target-dir=$backupdir/$dateddir > /app/dbascripts/log/xtrabackup.log 2>&1"
xtrabackup --databases="$DBS" --no-version-check --slave-info --safe-slave-backup --backup --target-dir=$backupdir/$dateddir > /app/dbascripts/log/xtrabackup.log 2>&1

if [ $? -ne 0 ] ; then
  log "xtrabackup failed. Exitting."
  exit 1
fi

# Apply logs
log "Apply logs to $backupdir/$dateddir ...."
## xtrabackup --apply-log  $backupdir/$dateddir > /app/dbascripts/log/xtrabackup.apply-logs.log 2>&1
xtrabackup --prepare  --target-dir=$backupdir/$dateddir > /app/dbascripts/log/xtrabackup.apply-logs.log 2>&1

if [ $? -ne 0 ] ; then
  log "Error during apply log phase. Exitting."
  exit 1
fi


log "Tarring backup to $backupdir/xtrabackup.${THIS_HOST}.${today}.tar.gz ... "
tar -cf $backupdir/xtrabackup.${THIS_HOST}.${today}.tar.gz --use-compress-program=/usr/bin/pigz -C $backupdir/$dateddir .
rm -rf $backupdir/$dateddir

exit 0

