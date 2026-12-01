You will create a small script to manage data backup folders. We will simulate connecting to another machine over a network by connecting to our local machine using the loopback address. You will create directory structures and manipulate them to perform daily backups of a directory on your Linux machine.

At the end of this assignment, you should have a script of your own making that you could use to back up your Linux servers on a schedule you determine. You could also use this method to perform remote backups of Windows workstations running SSH.  

REQUIREMENTS:

Your script should be scheduled in root's crontab to execute at 2:05 AM every Saturday (skills learned from Module 6). For your testing and demonstration purposes, you will likely also want a second cron entry (*/3 * * * * ) that runs more frequently to confirm that your script is working correctly. This example runs every 3 minutes.

```
echo "Installing to root crontab..."
- get the script name
- check if there's an existing entry for the script in the root cronttab
- if exists, print ("already installed")
- if not exists, add to root crontab via sudo, scheduled for 2:05AM every Saturday (5 2 * * SAT), print ("done.")
```

Your script should keep the 10 most recent backups and delete any backups older than those 10. Do not date the folder, it will back it too complex. Just call the backup folders backup0 for the most recent, backup1 for yesterday, backup2 for 2 days ago, and so forth. Before rotating the names of the directories, remove the backup10 folder and then move backup9 to backup 10, backup8 to backup9 Your script should use a loop to do this. (See Week 11 Task 6 for iteration scripting structures).

```
if backup9 exists, delete backup9
for (i=8; i>=0; i--):
  if backup{i} exists
    mv backup{i} backup{i+1}
```

Before pulling data over the network, your script should prepare a backup template folder that performs a differential backup using hard links to the previous backup. You should clone backup1 to a new backup0 using hardlinks. (See Week 11 Lab Task 6)

`cp -al backup1 backup0`

Your script should perform a secure backup over the simulated network using rsync. Pay attention to the need to remove files from the destination if they were removed on the source. (See Week 11 Lab Task 5)

```
rsync -av --delete -e ssh user@localhost:source_dir target_dir
# need to verify ssh access. running via cron, so connection should be passwordless
```

Your differential backup should consume additional storage only for files that changed since the previous backup (See Week 11 Lab Task 4). Use the stat command to verify that unchanged files have link counts greater than 1. 

Your script should generate log entries using the logger command so they can be reviewed with journalctl. Give these backups a custom topic name so you can see them separately when using the -t option in journalctl. Journald will automatically include the backup start and stop times if you perform the logger function at the time that the script starts and finishes. Also, log whether the backup was successful or unsuccessful.

```
(template) logger -i -t IT1510 -p {info,err} "{Message}"
logger -i -t IT1510 -p info "Starting backup service."
(if no existing entry in root crontab) logger -i -t IT1510 -p info "Installing to system crontab"
(if exit 0) logger -t IT1510 -p info "Backup complete."
(if exit 1) logger -t IT1510 -p err "Backup failed."
``` 
   
The output of the rsync should be redirected to a file in the backup directory for that day, so that files can be searched without searching the filesystem/directory. Use the -v option in rsync and the > to overwrite any prior file-based log (ie, can be a statically named file that was in yesterday's backup that you overwrite). Make sure to start the file with the start time of the backup and end the file with the end time (one way is to use the > for the start time write and >> for the rsync and >> for the finish time).

```
echo "Started: $(date +%FT%T) > backup.log
rsync -v ... >> backup.log 2>&1
echo "Finished: $(date +%FT%T) > backup.log
```

Submit your work in a Word document by pasting your script into the document. The script cannot be a screenshot. Also include screenshots of your crontab -l, the ls -l output of your backup folder showing all backups with timestamps, a stat command proving that one of the backup files uses hard links, the journalctl -t output showing the backup start and finish log entries, and the file log showing the rsync output with the backup start and end times.

