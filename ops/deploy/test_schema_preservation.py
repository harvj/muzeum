import copy
import unittest

import muzeum_deploy as deploy


class SchemaPreservationTests(unittest.TestCase):
    def setUp(self):
        self.schema = {
            'tables': ['catalog_track_slots'],
            'columns': [{'column_name': 'position', 'data_type': 'integer'}],
            'constraints': [{'conname': 'fk_existing'}],
            'triggers': [{'tgname': 'existing_trigger'}],
            'indexes': [{'indexname': 'index_recording_id', 'indisvalid': True, 'indisready': True}],
        }
        self.before = {'databases': {'primary': self.schema}}
        self.after = copy.deepcopy(self.before)

    def test_additive_changes_are_allowed(self):
        self.after['databases']['primary']['tables'].append('new_table')
        deploy.verify_schema_preservation(self.before, self.after)

    def test_existing_objects_are_preserved(self):
        for kind in self.schema:
            with self.subTest(kind=kind):
                after = copy.deepcopy(self.after)
                after['databases']['primary'][kind].clear()
                with self.assertRaisesRegex(RuntimeError, rf'primary\.{kind}'):
                    deploy.verify_schema_preservation(self.before, after)

    def test_no_special_case_allows_removing_an_existing_index(self):
        self.after['databases']['primary']['indexes'][0]['indexname'] = 'replacement_index'
        with self.assertRaisesRegex(RuntimeError, 'primary.indexes'):
            deploy.verify_schema_preservation(self.before, self.after)

    def prepare_track_id_transition(self):
        migration = deploy.TRACK_MBID_MIGRATION
        self.schema['columns'].append({
            'table_name': 'catalog_track_slots', 'column_name': 'track_mbid',
            'data_type': 'character varying', 'not_null': True,
        })
        self.before['pending'] = [dict(migration)]
        self.after = copy.deepcopy(self.before)
        self.after['pending'] = []
        self.after['databases']['primary']['versions'] = [migration['version']]
        self.after['databases']['primary']['columns'][-1]['not_null'] = False

    def test_reviewed_track_id_nullability_transition(self):
        self.prepare_track_id_transition()
        deploy.verify_schema_preservation(self.before, self.after)

    def test_track_id_transition_requires_exact_pending_hash_and_applied_version(self):
        self.prepare_track_id_transition()
        for key, value in [('sha256', '0' * 64), ('database', 'queue'), ('path', 'other.rb')]:
            with self.subTest(key=key):
                before = copy.deepcopy(self.before)
                before['pending'][0][key] = value
                with self.assertRaisesRegex(RuntimeError, 'primary.columns'):
                    deploy.verify_schema_preservation(before, self.after)
        self.after['databases']['primary']['versions'].clear()
        with self.assertRaisesRegex(RuntimeError, 'primary.columns'):
            deploy.verify_schema_preservation(self.before, self.after)

    def test_reviewed_track_id_transition_does_not_permit_other_schema_changes(self):
        self.prepare_track_id_transition()
        for kind in ['indexes', 'constraints', 'triggers']:
            with self.subTest(kind=kind):
                after = copy.deepcopy(self.after)
                after['databases']['primary'][kind].clear()
                with self.assertRaisesRegex(RuntimeError, rf'primary\.{kind}'):
                    deploy.verify_schema_preservation(self.before, after)
        self.after['databases']['primary']['columns'][-1]['data_type'] = 'text'
        with self.assertRaisesRegex(RuntimeError, 'primary.columns'):
            deploy.verify_schema_preservation(self.before, self.after)


    def test_native_capture_transition_requires_exact_hash_and_preserves_source_protections(self):
        migration = deploy.NATIVE_CAPTURE_MIGRATION
        self.schema['columns'].append({
            'table_name': 'scrobbles', 'column_name': 'lastfm_account_id',
            'data_type': 'bigint', 'not_null': True,
        })
        self.before['pending'] = [dict(migration)]
        self.after = copy.deepcopy(self.before)
        self.after['databases']['primary']['versions'] = [migration['version']]
        self.after['databases']['primary']['columns'][-1]['not_null'] = False
        deploy.verify_schema_preservation(self.before, self.after)
        self.before['pending'][0]['sha256'] = '0' * 64
        with self.assertRaisesRegex(RuntimeError, 'primary.columns'):
            deploy.verify_schema_preservation(self.before, self.after)
        self.before['pending'][0] = dict(migration)
        self.after['databases']['primary']['triggers'].clear()
        with self.assertRaisesRegex(RuntimeError, 'primary.triggers'):
            deploy.verify_schema_preservation(self.before, self.after)
