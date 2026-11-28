<?php

/**
 * @package   lizmap
 * @subpackage import
 * @author    3liz
 * @copyright 2011-2026 3liz
 * @link      http://3liz.com
 * @license   Mozilla Public License : http://www.mozilla.org/MPL/
 */
require_once __DIR__.'/importDBInstallTrait.php';

/**
 * Upgrade to 1.6.0: refuse the import when a rule or the duplicates check cannot be run.
 */
class importModuleUpgrader_1_5_1__1_6_0 extends \Jelix\Installer\Module\Installer
{
    use importDBInstallTrait;

    public $targetVersions = array(
        '1.6.0',
    );

    public $date = '2026-11-28';

    /**
     * Replace the SQL functions checking the rules and the duplicates.
     *
     * @param Jelix\Installer\Module\API\InstallHelpers $helpers Installer helpers
     */
    public function install(Jelix\Installer\Module\API\InstallHelpers $helpers)
    {
        $helpers->database()->useDbProfile('auth');

        // Run the SQL upgrade file
        $sql_file = $this->getPath().'install/sql/upgrade/upgrade_1.5.1_1.6.0.sql';
        $sql = jFile::read($sql_file);
        $db = $helpers->database()->dbConnection();
        $db->exec($sql);

        // Grant rights to the given PostgreSQL group on the schema objects
        $this->launchGrantIntoDb($db);
    }
}
