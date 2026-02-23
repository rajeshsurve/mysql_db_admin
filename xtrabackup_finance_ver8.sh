#!/usr/bin/bash

dir=`dirname $0`
prg=`basename $0`
tmp=$dir/$prg.$$.tmp
RC=0
THIS_HOST=$(hostname -s)
THIS_DOMAIN=$(hostname | awk -F. '{ print $2 }')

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

function log
{
  echo "`mysql -NB -e "SELECT DATE_FORMAT(now(), '%m/%d %H:%i:%s');"` $1"
}


trap 'rm -f ${tmp}* ; log "done."; end_run $RUN_ID $RC; exit' 0 1 2 3 9 15 19 23 24

sharedir=/mnt/backups/db/finance/xtrabackup
localxtrabackupdir=/app/mysql/xtrabackup
#backupdir="$(cat /etc/my.cnf | grep 'datadir.*=' | cut -d= -f2 | sed 's/ //g')/../xtrabackup"
dir_curr_date_time=$(mysql -NB -e "SELECT DATE_FORMAT(now(), '%Y%m%d_%H%i%S')")
backupdir=/app/mysql/xtrabackup/${dir_curr_date_time}
today=$(mysql -NB -e "SELECT DATE_FORMAT(now(), '%Y%m%d')")

log "======================================="
log "Starting $prg to $backupdir $RUN_CLAUSE"

log "Removing all but latest 3 backups from $sharedir ..." 
cd $sharedir
ls -1 | grep "^xtrabackup.${THIS_HOST}" | head --lines=-2
ls -1 | grep "^xtrabackup.${THIS_HOST}" | head --lines=-2 | xargs rm -rf

DBS=$(mysql -NB -e "show databases" | egrep -v "^finance_archive" | awk '{ printf "%s ",$1 }')

# Backup
log "Backing up to $backupdir ..."
echo "xtrabackup --databases=\"$DBS\" --no-version-check --slave-info $backupdir > /app/dbascripts/log/xtrabackup.log 2>&1"
xtrabackup --databases="$DBS" --no-version-check --slave-info --safe-slave-backup --backup --target-dir=$backupdir > /app/dbascripts/log/xtrabackup.log 2>&1

if [ $? -ne 0 ] ; then
  log "xtrabackup failed. Exitting."
  exit 1
fi

# Apply logs
log "Apply logs to $backupdir ...."
## xtrabackup --apply-log  $backupdir/$dateddir > /app/dbascripts/log/xtrabackup.apply-logs.log 2>&1
xtrabackup --prepare  --target-dir=$backupdir > /app/dbascripts/log/xtrabackup.apply-logs.log 2>&1

if [ $? -ne 0 ] ; then
  log "Error during apply log phase. Exitting."
  exit 1
fi

log "Tarring backup to ${sharedir}/xtrabackup.${THIS_HOST}.${today}.tar.gz ... "
tar -cf ${sharedir}/xtrabackup.${THIS_HOST}.${today}.tar.gz --use-compress-program=/usr/bin/pigz -C ${backupdir} .

#log "Move backup to: $sharedir"
#cd $backupdir
#mv xtrabackup.${THIS_HOST}.$today.tar.gz $sharedir

cd $localxtrabackupdir
rm -rf ${dir_curr_date_time}

exit 0

