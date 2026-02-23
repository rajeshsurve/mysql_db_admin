DBA_HOST=db-writer-dba-management.magnite-core.com
DBA_DB=dba
. /app/dbascripts/conf/master.cnf

DBAMYSQL="/usr/bin/mysql -NB -h $DBA_HOST -D $DBA_DB"

function log
{
  if [ "$2" == "" ] ; then
    MY_RUN_ID=$RUN_ID
  else
    MY_RUN_ID=$2
  fi 
  echo "`mysql -NB -e "SELECT DATE_FORMAT(now(), '%m/%d %H:%i:%s');"` $1"  
  MSG=$(echo $1 | sed -e "s/'/''/g")
  if [ $RUN_ID -gt 0 ] ; then
    $DBAMYSQL -e "call set_run_status($MY_RUN_ID, '$MSG')"
  fi
}

function start_run
{
   MY_JOB_ID=$1
   MY_STEP_ID=$2
   MY_PARENT_RUN_ID=$3
   if [ "$MY_STEP_ID" == "" ] ; then
     MY_STEP_ID=0
   fi
   if [ "$MY_PARENT_RUN_ID" == "" ] ; then
     MY_PARENT_RUN_ID=0
   fi
   MY_RUN_ID=`$DBAMYSQL -e "SELECT start_run($MY_JOB_ID,$MY_STEP_ID,$MY_PARENT_RUN_ID)"`
   echo "$MY_RUN_ID"
}

function end_run
{
   MY_RUN_ID=$1
   MY_RETURN_CODE=$2
   $DBAMYSQL -e "CALL end_run($MY_RUN_ID,$MY_RETURN_CODE)"
}

function start_step
{
  MY_RUN_ID=$1
  MY_STEP_NAME="$2"
  MY_STEP_ID=`$DBAMYSQL -e "SELECT start_step($MY_RUN_ID, '$MY_STEP_NAME')"`
  echo "$MY_STEP_ID"
}

