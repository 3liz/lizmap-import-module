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
 * Upgrade to 1.5.1: fix the order of the values inserted in the target table.
 */
class importModuleUpgrader_1_5_0__1_5_1 extends \Jelix\Installer\Module\Installer
{
    use importDBInstallTrait;

    public $targetVersions = array(
        '1.5.1',
    );

    public $date = '2026-11-28';

    /**
     * Replace the SQL function importing the data into the target table.
     *
     * @param Jelix\Installer\Module\API\InstallHelpers $helpers Installer helpers
     */
    public function install(Jelix\Installer\Module\API\InstallHelpers $helpers)
    {
        $helpers->database()->useDbProfile('auth');

        // Run the SQL upgrade file
        $sql_file = $this->getPath().'install/sql/upgrade/upgrade_1.5.0_1.5.1.sql';
        $sql = jFile::read($sql_file);
        $db = $helpers->database()->dbConnection();
        $db->exec($sql);

        // Grant rights to the given PostgreSQL group on the schema objects
        $this->launchGrantIntoDb($db);
    }
}
